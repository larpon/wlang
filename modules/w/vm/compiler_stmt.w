// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.bytecode
$import w.types

// import w.token

pub fn (c &Compiler) stmt(id ast.StmtId) {
	stmt := c.ast.stmt(id)
	if c.config.enable_backtrace {
		line := stmt.pos.line
		if line != c.cur_line {
			c.cur_line = line
			c.emit_op(.debug)
			c.emit_byte(0) // kind = line
			c.emit_short(u16(line))
		}
		src := stmt.pos.input_id
		if src != c.cur_source {
			c.cur_source = src
			c.emit_op(.debug)
			c.emit_byte(2) // kind = source
			c.emit_short(u16(src))
		}
	}
	match stmt.kind {
		.block {
			c.block_stmt(stmt)
		}
		.expr_stmt {
			c.expr(stmt.data.es.expr)
			expr :: c.ast.expr(stmt.data.es.expr)
			// Assignments should be stack-neutral (set ops pop their value); skip the pop to avoid leaks.
			// IfExpr in statement position (is_expr == false) is already stack-neutral.
			if expr.kind == .assign {} else if expr.kind == .if_expr {
				if expr.data.if.is_expr {
					c.emit_op(.pop)
				}
			} else {
				c.emit_op(.pop)
			}
		}
		.for_stmt {
			c.for_stmt(stmt)
		}
		.break_stmt {
			c.break_stmt(stmt)
		}
		.continue_stmt {
			c.continue_stmt(stmt)
		}
		.decl {
			c.decl_stmt(stmt)
		}
		.struct_decl {
			c.union_or_struct_decl_stmt(stmt)
		}
		.enum_decl {
			c.enum_decl_stmt(stmt)
		}
		.alias_decl {
			c.alias_decl_stmt(stmt)
		}
		.assert_stmt {
			// comptime `$if` compile of the program AST, `finalize` rewrites asserts later (`cat/assert.w`)
		}
		.print_stmt {
			c.print_stmt(stmt)
		}
		.semicolon {}
		.c_block {}
		.return_stmt {
			c.return_stmt(stmt)
		}
		.error_stmt {
			eprintln('(${@code.file}:${@code.line}) unexpected ErrorStmt encountered during bytecode compilation')
		}
		.comptime_stmt {
			if c.config.mode != .comptime {
				// All `$if`, `$load`, `$import` ... statements should have been handled at compile time.
				panic('(${@code.file}:${@code.line}) the compile time statement `\$${stmt.data.ct.ct_ident}` should have been handled in the CAT')
			}
		}
		.import_stmt {
			// ImportStmt is an internal statement on `CompTimeStmt` they should not reach this point
			panic('(${@code.file}:${@code.line}) ImportStmt should have been handled in the CAT')
		}
		.context_push {
			c.context_push_stmt(stmt)
		}
		.defer_stmt {
			panic('(${@code.file}:${@code.line}) DeferStmt should have been rewritten by CAT')
		}
		.mark {
			match stmt.data.mark.mark_kind {
				.context_init_end {
					c.emit_op(.context_init_end)
				}
				.builtin_end {
					c.emit_op(.builtin_end)
				}
				.main_start {}
				.deleted {
					panic('(${@code.file}:${@code.line}) Unexpected MarkStmt{.${stmt.data.mark.mark_kind}} reached')
				}
			}
		}
	}
}

pub fn (c &Compiler) block_stmt(stmt ast.Stmt) {
	if stmt.data.block.is_scoped {
		prev_num_defs := c.num_defs

		for stm in stmt.data.block.body {
			c.stmt(stm)
		}

		// Remove symbols defined in this block scope
		c.delete_anon_local_symbols(prev_num_defs)
		c.restore_num_defs(prev_num_defs)
	} else {
		for stm in stmt.data.block.body {
			c.stmt(stm)
		}
	}
}

pub fn (c &Compiler) decl_stmt(stmt ast.Stmt) {
	value := stmt.data.decl.value
	value_expr := c.ast.expr(value)

	// FFI function declarations `fn X(...) $foreign lib` does not produce a closure
	if value_expr.kind == .fn_expr {
		if c.ast.fn_data(value_expr).foreign_lib != '' {
			return
		}
	}

	// FFI variable bindings `x :<type>: $foreign lib` reads/writes through `read_ffi_var` / `write_ffi_var`.
	if stmt.data.decl.foreign_lib != '' {
		return
	}

	// NOTE: methods and module fns are keyed by full scope id to allow fn, methods in program/module scopes to coexist
	symbol_ident := if value_expr.kind == .fn_expr && (c.ast.fn_data(value_expr).is_method || c.ast.kind == .module) {
		ast.fn_scope_id(c.types_reg(), c.ast.fn_data(value_expr))
	} else {
		stmt.data.decl.ident
	}
	declared := c.define_var(symbol_ident, is_const: stmt.data.decl.hints.has(.const))

	decl_tid := u16(bytecode.c_rt_none)
	// anonymous functions are values and declaration address could be saved?? (`arr << fn () {}` pushes `&tmp`)
	if value_expr.kind != .fn_expr || (c.ast.fn_data(value_expr).is_anonymous && stmt.data.decl.type_hint_tid > 0) {
		if stmt.data.decl.type_hint_tid > 0 {
			decl_tid = c.rt_type_id(stmt.data.decl.type_hint_tid, stmt.data.decl.scope_id)
		}
		if decl_tid == u16(bytecode.c_rt_none) {
			decl_tid = c.var_type_id(stmt.data.decl.ident, stmt.data.decl.scope_id)
		}
		if decl_tid == u16(bytecode.c_rt_none) {
			decl_tid = c.expr_type_id(value, stmt.data.decl.scope_id)
		}
	}
	symbol := c.give_storage(declared, decl_tid, by_value: true)
	if c.ast.kind == .module && symbol.scope == .global && value_expr.kind != .fn_expr {
		mfacts := c.facts()
		c.symbols[mfacts.intern('${c.ast.scope_id}.${stmt.data.decl.ident}'@(mfacts.allocator))] = symbol
	}

	num_defs :: c.num_defs
	init_temps :: symbol.scope == .global && c.init_temp_slot > 0
	if init_temps {
		c.num_defs = c.init_temp_slot
	}

	if symbol.in_data {
		c.emit_addr_of_symbol(symbol, stmt.pos)
		c.expr(value)
		c.emit_op_short(.store, symbol.type_id)
		if init_temps {
			c.num_defs = num_defs
		}
		return
	}

	c.expr(value)
	if init_temps {
		c.num_defs = num_defs
	}

	// :: = const, := = variable
	if symbol.scope == .global {
		c.emit_op_short(.set_global, u16(symbol.index))
	} else if symbol.scope == .local {
		c.emit_op_short(.set_local, u16(symbol.index))
	} else {
		panic('(${@code.file}:${@code.line}) unsupported scope ${symbol.scope}')
	}
}

pub fn (c &Compiler) union_or_struct_decl_stmt(stmt ast.Stmt) {
	scope := if c.ast.struct_decl_data(stmt).is_union { Scope.union } else { .struct }
	c.define_var(c.ast.struct_decl_data(stmt).ident, scope: scope, has_scope: true, is_const: true)
	// NOTE: field names are not symbols
}

pub fn (c &Compiler) enum_decl_stmt(stmt ast.Stmt) {
	c.define_var(c.ast.enum_decl_data(stmt).ident, scope: .enum, has_scope: true, is_const: true)
}

pub fn (c &Compiler) alias_decl_stmt(stmt ast.Stmt) {
	c.define_var(stmt.data.alias_decl.ident, scope: .alias, has_scope: true, is_const: true)
}

pub fn (c &Compiler) context_push_stmt(stmt ast.Stmt) {
	save_slot := c.add_frame_slot(c.context_type_id(), u16(bytecode.c_rt_none))
	c.emit_op_u32(.context_push, save_slot)
	c.stmt(stmt.data.defer.stmt_body)
	c.emit_op_u32(.context_pop, save_slot)
}

pub fn (c &Compiler) print_stmt(stmt ast.Stmt) {
	c.expr(stmt.data.print.expr)
	c.emit_op_byte(.print, u8(stmt.data.print.print_kind))
}

// is_ierror_expr returns `true` if expression `id` is of builtin type `IError`.
fn (c &Compiler) is_ierror_expr(id ast.ExprId) bool {
	cat_t := c.ast.expr_type(id)
	if cat_t > 0 {
		return c.types_reg().unwrap_alias(cat_t) == c.find_type(w.c_builtin_ierror_ident, w.c_global_ident)
	}
	expr := c.ast.expr(id)
	if expr.kind != .ident {
		return false
	}
	ierror_type :: c.type_id_of_ident(w.c_builtin_ierror_ident, w.c_global_ident) or { return false }
	return c.expr_type_of(expr, expr.data.ident.scope_id) == ierror_type
}

pub fn (c &Compiler) return_stmt(stmt ast.Stmt) {
	if stmt.data.es.expr == ast.c_nothing {
		c.emit_op(.return)
		return
	}
	ts := c.types_reg()
	ret_kind :: if c.cur_return_type != types.c_tid_nothing { ts.kind_of(c.cur_return_type) } else { .void_type }
	expr := c.ast.expr(stmt.data.es.expr)

	if expr.kind == .nil_lit && expr.is_none {
		c.emit_op(.return_none)
		return
	}

	if ret_kind == .result && c.ast.is_error_call(expr) {
		c.expr(stmt.data.es.expr)
		c.emit_op(.return_err)
		return
	}

	if ret_kind == .result && c.is_ierror_expr(stmt.data.es.expr) {
		c.expr(stmt.data.es.expr)
		c.emit_op(.return_err)
		return
	}

	if (ret_kind == .option || ret_kind == .result) && c.call_returns_option_result(expr) {
		c.expr(stmt.data.es.expr)
		c.emit_op(.return_propagate)
		return
	}
	c.expr(stmt.data.es.expr)
	c.emit_op(.return_value)
}

pub fn (c &Compiler) for_stmt(stmt ast.Stmt) {
	patch_from := c.code_end()
	defer {
		// Find any placeholder instructions (which will be .loop_end in the bytecode) and replace them with real jumps.
		// These are typically emitted by `break` statements.
		c.patch_ends(.loop_end, patch_from)
		c.patch_label_jumps(stmt.data.for.label, false, c.code_end())
	}
	match stmt.data.for.style {
		.for {
			c.for_stmt_classic(stmt)
		}
		.while {
			c.for_stmt_while(stmt)
		}
		.for_in_range {
			c.for_stmt_in_range(stmt)
		}
		.for_in_array {
			c.error('(${@code.file}:${@code.line}) ForStmt{.for_in_array} should have been desugared by CAT'@error,
				pos: stmt.pos
			)
		}
	}
}

fn (c &Compiler) for_stmt_in_range(stmt ast.Stmt) {
	if stmt.data.for.cond == ast.c_nothing {
		c.error('(${@code.file}:${@code.line}) for in range missing start expression'@error, pos: stmt.pos)
		return
	}
	start := stmt.data.for.cond

	if stmt.data.for.incr == ast.c_nothing {
		c.error('(${@code.file}:${@code.line}) for in range missing end expression'@error, pos: stmt.pos)
		return
	}
	end := stmt.data.for.incr

	c.expr(start)
	symbol := c.define_var(stmt.data.for.ident, is_const: false)
	if symbol.scope == .global {
		c.emit_op_short(.set_global, u16(symbol.index))
	} else {
		c.emit_op_short(.set_local, u16(symbol.index))
	}

	loop_start_pos := c.code_end()

	for prelude_stmt in stmt.data.for.prelude {
		c.stmt(prelude_stmt)
	}

	// condition n < end
	c.load_symbol(symbol)
	c.expr(end)
	c.emit_op(.lt)
	exit_jump := c.emit_jump(.jump_if_false)
	c.emit_op(.pop) // eat condition bool

	continues_from := c.continues.len
	c.stmt(stmt.data.for.stmt_body)
	c.patch_jumps_to(&c.continues, continues_from, c.code_end())
	c.patch_label_jumps(stmt.data.for.label, true, c.code_end())

	// increment n = n + 1
	c.load_symbol(symbol)
	c.emit_constant(1)
	c.emit_op(.add)
	if symbol.scope == .global {
		c.emit_op_short(.set_global, u16(symbol.index))
	} else {
		c.emit_op_short(.set_local, u16(symbol.index))
	}

	// Loop back
	c.emit_loop(loop_start_pos)

	// Patch exit
	c.patch_jump(exit_jump, c.code_end())
	c.emit_op(.pop) // eat false condition bool
}

fn (c &Compiler) for_stmt_while(stmt ast.Stmt) {
	loop_start_pos := c.code_end()

	for prelude_stmt in stmt.data.for.prelude {
		c.stmt(prelude_stmt)
	}

	exit_jump := -1
	if stmt.data.for.cond != ast.c_nothing {
		c.expr(stmt.data.for.cond) // initializer or while-condition
		// if c.is_last_op(.pop) {
		// 	c.remove_last_op()
		// }
		exit_jump = c.emit_jump(.jump_if_false)
		c.emit_op(.pop) // eat condition result left on the stack.
	} else {
		c.error('(${@code.file}:${@code.line}) while-style for loops should always have a condition available'@error,
			pos: stmt.pos
		)
		return
	}
	continues_from := c.continues.len
	c.stmt(stmt.data.for.stmt_body)
	c.patch_jumps_to(&c.continues, continues_from, c.code_end())
	c.patch_label_jumps(stmt.data.for.label, true, c.code_end())

	c.emit_loop(loop_start_pos)

	c.patch_jump(exit_jump, c.code_end())
	c.emit_op(.pop)
}

fn (c &Compiler) for_stmt_classic(stmt ast.Stmt) {
	// initializer
	if stmt.data.for.init != ast.c_nothing {
		c.stmt(stmt.data.for.init)
	}

	loop_start_pos := c.code_end()

	for prelude_stmt in stmt.data.for.prelude {
		c.stmt(prelude_stmt)
	}

	// for exit / condition
	exit_jump := -1
	if stmt.data.for.cond != ast.c_nothing {
		c.expr(stmt.data.for.cond)
		// Jump out of the loop if the condition is false.
		exit_jump = c.emit_jump(.jump_if_false)
		c.emit_op(.pop) // eat condition result left on the stack.
	}

	continues_from := c.continues.len
	c.stmt(stmt.data.for.stmt_body)
	c.patch_jumps_to(&c.continues, continues_from, c.code_end())
	c.patch_label_jumps(stmt.data.for.label, true, c.code_end())

	// increment
	if stmt.data.for.incr != ast.c_nothing {
		c.expr(stmt.data.for.incr)
		// Assignments should be stack neutral
		if c.ast.expr(stmt.data.for.incr).kind != .assign {
			c.emit_op(.pop) // eat increment result left on the stack.
		}
	}

	c.emit_loop(loop_start_pos)

	if exit_jump != -1 {
		c.patch_jump(exit_jump, c.code_end())
		c.emit_op(.pop) // condition
	}
}

pub fn (c &Compiler) break_stmt(stmt ast.Stmt) {
	if stmt.data.scoperef.label != '' {
		c.label_jumps << LabelJump{
			label: stmt.data.scoperef.label
			jump:  c.emit_jump(.jump)
		}
		return
	}
	// Jump to end of current innermost loop.
	c.emit_jump(.loop_end)
}

pub fn (c &Compiler) continue_stmt(stmt ast.Stmt) {
	if stmt.data.scoperef.label != '' {
		c.label_jumps << LabelJump{
			label:       stmt.data.scoperef.label
			jump:        c.emit_jump(.jump)
			is_continue: true
		}
		return
	}
	c.continues << c.emit_jump(.jump)
}

pub struct LabelJump {
	label       string
	jump        int
	is_continue bool
}

// patch_label_jumps patches the `continue <label>` (`is_continue`) or `break <label>` jumps of the loop `label` to `target`.
fn (c &Compiler) patch_label_jumps(label string, is_continue bool, target u32) {
	if label == '' {
		return
	}
	i := 0
	for i < int(c.label_jumps.len) {
		lj := c.label_jumps[i]
		if lj.label == label && lj.is_continue == is_continue {
			c.patch_jump(lj.jump, target)
			c.label_jumps.delete(i)
			continue
		}
		i++
	}
}
