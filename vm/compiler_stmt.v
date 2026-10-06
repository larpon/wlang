// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.ast
import w.bytecode as bc
import w.facts as _
import w.types
// import w.token

pub fn (mut c Compiler) stmt(id ast.StmtId) {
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
	match stmt {
		ast.AssertStmt {
			// comptime `$if` compile of the program AST, `finalize` rewrite asserts later (`cat/assert.v`)
		}
		ast.BlockStmt {
			c.block_stmt(stmt)
		}
		ast.ExprStmt {
			c.expr(stmt.expr)
			expr := c.ast.expr(stmt.expr)
			// Assignments should be stack-neutral (set ops pop their value); skip the pop to avoid leaks.
			// IfExpr in statement position (is_expr == false) is already stack-neutral.
			if expr is ast.AssignExpr {
			} else if expr is ast.IfExpr {
				if expr.is_expr {
					c.emit_op(.pop)
				}
			} else {
				c.emit_op(.pop)
			}
		}
		ast.ForStmt {
			c.for_stmt(stmt)
		}
		ast.BreakStmt {
			c.break_stmt(stmt)
		}
		ast.ContinueStmt {
			c.continue_stmt(stmt)
		}
		ast.DeclStmt {
			c.decl_stmt(stmt)
		}
		ast.UnionOrStructDeclStmt {
			c.union_or_struct_decl_stmt(stmt)
		}
		ast.EnumDeclStmt {
			c.enum_decl_stmt(stmt)
		}
		ast.AliasDeclStmt {
			c.alias_decl_stmt(stmt)
		}
		ast.PrintStmt {
			c.print_stmt(stmt)
		}
		ast.SemicolonStmt {}
		ast.CBlockStmt {}
		ast.ReturnStmt {
			c.return_stmt(stmt)
		}
		ast.ErrorStmt {
			eprintln('(${@FILE_LINE}) unexpected ErrorStmt encountered during bytecode compilation:\n${stmt}')
		}
		ast.CompTimeStmt {
			if c.config.mode != .comptime {
				// All `$if`, `$load`, `$import` ... statements should have been handled at compile time.
				panic('(${@FILE_LINE}) the compile time statement `\$${stmt.ident}` should have been handled in the CAT:\n${stmt}')
			}
		}
		ast.ImportStmt {
			// ImportStmt is an internal statement on `CompTimeStmt` they should not reach this point
			panic('(${@FILE_LINE}) ImportStmt should have been handled in the CAT:\n${stmt}')
		}
		ast.ContextPushStmt {
			c.context_push_stmt(stmt)
		}
		ast.DeferStmt {
			panic('(${@FILE_LINE}) DeferStmt should have been rewritten by CAT:\n${stmt}')
		}
		ast.MarkStmt {
			match stmt.kind {
				.context_init_end {
					c.emit_op(.context_init_end)
				}
				.builtin_end {
					c.emit_op(.builtin_end)
				}
				.deleted {
					panic('(${@FILE_LINE}) Unexpected MarkStmt{.${stmt.kind}} reached')
				}
			}
		}
	}
}

pub fn (mut c Compiler) block_stmt(stmt ast.BlockStmt) {
	if stmt.is_scoped {
		prev_num_defs := c.num_defs

		for stm in stmt.body {
			c.stmt(stm)
		}

		// Remove symbols defined in this block scope
		c.delete_anon_local_symbols(prev_num_defs)
		c.restore_num_defs(prev_num_defs)
	} else {
		for stm in stmt.body {
			c.stmt(stm)
		}
	}
}

pub fn (mut c Compiler) decl_stmt(stmt ast.DeclStmt) {
	$if trace_compiler ? {
		eprintln('${c.config.wtrace.indent('>')} (${ptr_str(c)}) ${@FN} "${stmt.ident}"')
		defer(fn) { eprintln('${c.config.wtrace.indent('<')} (${ptr_str(c)}) ${@FN} "${stmt.ident}"') }
	}
	value := stmt.value
	value_expr := c.ast.expr(value)

	// FFI function declarations `fn X(...) $foreign lib` does not produce a closure
	if value_expr is ast.FnExpr {
		if value_expr.foreign != none {
			return
		}
	}

	// FFI variable bindings `x :<type>: $foreign lib` reads/writes through `read_ffi_var` / `write_ffi_var`.
	if stmt.foreign != none {
		return
	}

	// NOTE: methods and module fns are keyed by full scope id to allow fn, methods in program/module scopes to coexist
	symbol_ident := if value_expr is ast.FnExpr && (value_expr.is_method || c.ast.type == .module) {
		value_expr.scope_id()
	} else {
		stmt.ident
	}
	declared := c.define_var(symbol_ident, is_const: stmt.hints.has(.const))

	mut decl_tid := bc.c_rt_none
	if value_expr !is ast.FnExpr {
		decl_tid = c.var_type_id(stmt.ident, stmt.scope_id)
		if decl_tid == bc.c_rt_none {
			decl_tid = c.expr_type_id(value_expr, stmt.scope_id)
		}
	}
	symbol := c.give_storage(declared, decl_tid, by_value: true)
	if c.ast.type == .module && symbol.scope == .global && value_expr !is ast.FnExpr {
		c.symbols['${c.ast.scope_id}.${stmt.ident}'] = symbol
	}

	num_defs := c.num_defs
	init_temps := symbol.scope == .global && c.init_temp_slot > 0
	if init_temps {
		c.num_defs = c.init_temp_slot
	}
	defer {
		if init_temps {
			c.num_defs = num_defs
		}
	}

	if symbol.in_data {
		c.emit_addr_of_symbol(symbol, stmt.pos)
		c.expr(value)
		c.emit_op_short(.store, symbol.type_id)
		return
	}

	c.expr(value)

	// :: = const, := = variable
	if symbol.scope == .global {
		c.emit_op_short(.set_global, u16(symbol.index))
	} else if symbol.scope == .local {
		c.emit_op_short(.set_local, u16(symbol.index))
	} else {
		panic('(${@FILE_LINE}) unsupported scope ${symbol.scope}')
	}
}

pub fn (mut c Compiler) union_or_struct_decl_stmt(stmt ast.UnionOrStructDeclStmt) {
	scope := if stmt.is_union { Scope.union } else { Scope.struct }
	c.define_var(stmt.ident, scope: scope, is_const: true)
	// NOTE: field names are not symbols
}

pub fn (mut c Compiler) enum_decl_stmt(stmt ast.EnumDeclStmt) {
	c.define_var(stmt.ident, scope: .enum, is_const: true)
}

pub fn (mut c Compiler) alias_decl_stmt(stmt ast.AliasDeclStmt) {
	c.define_var(stmt.ident, scope: .alias, is_const: true)
}

pub fn (mut c Compiler) context_push_stmt(stmt ast.ContextPushStmt) {
	save_offset := c.alloc_frame_data_for(c.context_type_id())
	c.emit_op_u32(.context_push, save_offset)
	c.stmt(stmt.body)
	c.emit_op_u32(.context_pop, save_offset)
}

pub fn (mut c Compiler) print_stmt(stmt ast.PrintStmt) {
	c.expr(stmt.expr)
	c.emit_op_byte(.print, u8(stmt.kind))
}

pub fn (mut c Compiler) return_stmt(stmt ast.ReturnStmt) {
	if stmt.expr == ast.c_nothing {
		c.emit_op(.return)
		return
	}
	ret_type := c.cur_return_type or { types.Type(types.c_type_void) }
	expr := c.ast.expr(stmt.expr)

	if expr.is_none() {
		c.emit_op(.return_none)
		return
	}

	if ret_type is types.ResultType && expr.is_error_call(c.ast) {
		c.expr(stmt.expr)
		c.emit_op(.return_err)
		return
	}

	if ret_type is types.ResultType && expr is ast.IdentExpr && expr.value == w.c_or_err_ident {
		c.expr(stmt.expr)
		c.emit_op(.return_err)
		return
	}

	if (ret_type is types.OptionType || ret_type is types.ResultType)
		&& c.call_returns_option_result(expr) {
		c.expr(stmt.expr)
		c.emit_op(.return_propagate)
		return
	}
	c.expr(stmt.expr)
	c.emit_op(.return_value)
}

pub fn (mut c Compiler) for_stmt(stmt ast.ForStmt) {
	patch_from := c.code_end()
	defer {
		// Find any placeholder instructions (which will be .loop_end in the bytecode) and replace them with real jumps.
		// These are typically emitted by `break` statements.
		c.patch_ends(.loop_end, patch_from)
		c.patch_label_breaks(stmt.label)
	}
	match stmt.style {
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
			c.error('(${@FILE_LINE}) ForStmt{.for_in_array} should have been desugared by CAT',
				pos: stmt.pos
			)
		}
	}
}

fn (mut c Compiler) for_stmt_in_range(stmt ast.ForStmt) {
	if stmt.cond == ast.c_nothing {
		c.error('(${@FILE_LINE}) for in range missing start expression', pos: stmt.pos)
		return
	}
	start := stmt.cond

	if stmt.incr == ast.c_nothing {
		c.error('(${@FILE_LINE}) for in range missing end expression', pos: stmt.pos)
		return
	}
	end := stmt.incr

	c.expr(start)
	symbol := c.define_var(stmt.ident, is_const: false)
	if symbol.scope == .global {
		c.emit_op_short(.set_global, u16(symbol.index))
	} else {
		c.emit_op_short(.set_local, u16(symbol.index))
	}

	loop_start_pos := c.code_end()

	for prelude_stmt in stmt.prelude {
		c.stmt(prelude_stmt)
	}

	// condition n < end
	c.load_symbol(symbol)
	c.expr(end)
	c.emit_op(.lt)
	exit_jump := c.emit_jump(.jump_if_false)
	c.emit_op(.pop) // eat condition bool

	continues_from := c.continues.len
	c.stmt(stmt.body)
	c.patch_jumps_to(mut c.continues, continues_from, c.code_end())
	c.patch_label_continues(stmt.label, c.code_end())

	// increment n = n + 1
	c.load_symbol(symbol)
	c.emit_constant(int(1))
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

fn (mut c Compiler) for_stmt_while(stmt ast.ForStmt) {
	loop_start_pos := c.code_end()

	for prelude_stmt in stmt.prelude {
		c.stmt(prelude_stmt)
	}

	mut exit_jump := -1
	if stmt.cond != ast.c_nothing {
		c.expr(stmt.cond) // initializer or while-condition
		// if c.is_last_op(.pop) {
		// 	c.remove_last_op()
		// }
		exit_jump = c.emit_jump(.jump_if_false)
		c.emit_op(.pop) // eat condition result left on the stack.
	} else {
		c.error('(${@FILE_LINE}) while-style for loops should always have a condition available',
			pos: stmt.pos
		)
		return
	}
	continues_from := c.continues.len
	c.stmt(stmt.body)
	c.patch_jumps_to(mut c.continues, continues_from, c.code_end())
	c.patch_label_continues(stmt.label, c.code_end())

	c.emit_loop(loop_start_pos)

	c.patch_jump(exit_jump, c.code_end())
	c.emit_op(.pop)
}

fn (mut c Compiler) for_stmt_classic(stmt ast.ForStmt) {
	// initializer
	if stmt.init != ast.c_nothing {
		c.stmt(stmt.init)
	}

	loop_start_pos := c.code_end()

	for prelude_stmt in stmt.prelude {
		c.stmt(prelude_stmt)
	}

	// for exit / condition
	mut exit_jump := -1
	if stmt.cond != ast.c_nothing {
		c.expr(stmt.cond)
		// Jump out of the loop if the condition is false.
		exit_jump = c.emit_jump(.jump_if_false)
		c.emit_op(.pop) // eat condition result left on the stack.
	}

	continues_from := c.continues.len
	c.stmt(stmt.body)
	c.patch_jumps_to(mut c.continues, continues_from, c.code_end())
	c.patch_label_continues(stmt.label, c.code_end())

	// increment
	if stmt.incr != ast.c_nothing {
		c.expr(stmt.incr)
		// Assignments should be stack neutral
		if c.ast.expr(stmt.incr) !is ast.AssignExpr {
			c.emit_op(.pop) // eat increment result left on the stack.
		}
	}

	c.emit_loop(loop_start_pos)

	if exit_jump != -1 {
		c.patch_jump(exit_jump, c.code_end())
		c.emit_op(.pop) // condition
	}
}

pub fn (mut c Compiler) break_stmt(stmt ast.BreakStmt) {
	if stmt.label != '' {
		c.label_breaks[stmt.label] << c.emit_jump(.jump)
		return
	}
	// Jump to end of current innermost loop.
	c.emit_jump(.loop_end)
}

pub fn (mut c Compiler) continue_stmt(stmt ast.ContinueStmt) {
	if stmt.label != '' {
		c.label_continues[stmt.label] << c.emit_jump(.jump)
		return
	}
	c.continues << c.emit_jump(.jump)
}

fn (mut c Compiler) patch_label_continues(label string, target u32) {
	if label == '' {
		return
	}
	for j in c.label_continues[label] or { [] } {
		c.patch_jump(j, target)
	}
	c.label_continues.delete(label)
}

fn (mut c Compiler) patch_label_breaks(label string) {
	if label == '' {
		return
	}
	for j in c.label_breaks[label] or { [] } {
		c.patch_jump(j, c.code_end())
	}
	c.label_breaks.delete(label)
}
