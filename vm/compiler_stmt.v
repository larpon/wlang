// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module vm

import w
import w.ast
import w.types
import w.facts as _ { ScopeKey }
// import w.token

pub fn (mut c Compiler) stmt(stmt ast.Stmt) {
	match stmt {
		ast.BlockStmt {
			c.block_stmt(stmt)
		}
		ast.ExprStmt {
			c.expr(stmt.expr)
			c.emit_op(.pop)
		}
		ast.IfStmt {
			c.if_stmt(stmt)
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
		ast.StructDeclStmt {
			c.struct_decl_stmt(stmt)
		}
		ast.AssertStmt {
			c.assert_stmt(stmt)
		}
		ast.PrintStmt {
			c.print_stmt(stmt)
		}
		ast.SemicolonStmt {}
		ast.ReturnStmt {
			c.return_stmt(stmt)
		}
		ast.ErrorStmt {
			eprintln('(${@FILE_LINE}) unexpected ErrorStmt encountered during bytecode compilation:\n${stmt}')
		}
		ast.CompTimeStmt {
			// TODO: decide if we just ignore, add a -d xyz, or let the compiler know the CAT is doing comptime now
			eprintln('TODO: (${@FILE_LINE}) the compile time statement "${stmt.ident}" should have been handled in the CAT. Maybe the CAT is calling this function, in which case it is maybe ok?')
			// panic('(${@FILE_LINE}) the compile time statement "${stmt.ident}" should have been handled in the CAT:\n${stmt}')
		}
		ast.ImportStmt {
			// ImportStmt is resolved at compile time (CAT stage) and should never reach the VM compiler
			eprintln('TODO: (${@FILE_LINE}) ImportStmt should have been handled in the CAT:\n${stmt}')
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
		c.num_defs = prev_num_defs
	} else {
		for stm in stmt.body {
			c.stmt(stm)
		}
	}
}

pub fn (mut c Compiler) if_stmt(stmt ast.IfStmt) {
	c.expr(stmt.cond)

	if_false_jump_pos := c.emit_jump(.jump_if_false) // when `if` expr is `false` jump to this position

	c.stmt(stmt.body) // "Consequence" -> if { <consequence> }

	if_returns := c.get_last_op() in c_return_op_codes

	if c.is_last_op(.pop) {
		c.remove_last_op()
	}

	has_elseif := stmt.elseif.len > 0
	has_else := stmt.else != none

	c.exits.clear()

	if if_returns {
		c.emit_jump(.code_end)
	} else {
		c.exits << c.emit_jump(.jump) // when `if` is done executing it's body go to this position
	}
	mut elseif_false_jump_pos := -1
	if has_elseif {
		c.patch_jump(if_false_jump_pos, c.code_end()) // if top `if` expr is `false` it should go here.
		for stmt_elif in stmt.elseif {
			if elseif_false_jump_pos > -1 {
				c.patch_jump(elseif_false_jump_pos, c.code_end()) // if top `if`` expr is `false` it should go here.
			}
			c.expr(stmt_elif.cond)

			elseif_false_jump_pos = c.emit_jump(.jump_if_false) // if this `elseif` is false it should go here.

			c.stmt(stmt_elif.body) // "Consequence" -> else if { <consequence> }
			elseif_returns := c.get_last_op() in c_return_op_codes

			if c.is_last_op(.pop) {
				c.remove_last_op()
			}

			if elseif_returns {
				c.emit_jump(.code_end)
			} else {
				c.exits << c.emit_jump(.jump)
			}
		}
	}

	if stmt_else := stmt.else {
		if has_elseif {
			if elseif_false_jump_pos > -1 {
				c.patch_jump(elseif_false_jump_pos, c.code_end()) // if last `else if`` expr is `false` it should go here.
			}
		} else {
			c.patch_jump(if_false_jump_pos, c.code_end()) // if top `if` expr is `false` it should go here.
		}
		c.stmt(stmt_else) // "Alternative" -> else { <alternative> }
		// else_returns := c.get_last_op() in [bc.OpCode.return, .return_value]
		if c.is_last_op(.pop) {
			c.remove_last_op()
		}
	} else {
		c.emit_op(.nil)
		if elseif_false_jump_pos > -1 {
			c.patch_jump(elseif_false_jump_pos, c.code_end()) // if top `if`` expr is `false` it should go here.
		}
	}

	after_else_pos := c.code_end()

	if !has_elseif && !has_else {
		c.patch_jump(if_false_jump_pos, after_else_pos) // if top `if` expr is `false` it should go here.
	}
	// else {
	for exit_pos in c.exits {
		c.patch_jump(exit_pos, after_else_pos)
	}
	//}
}

pub fn (mut c Compiler) decl_stmt(stmt ast.DeclStmt) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${stmt.ident}"')
		defer(fn) { eprintln('< (${ptr_str(c)}) ${@FN} "${stmt.ident}"') }
	}
	value := stmt.value

	symbol := c.define_var(stmt.ident, is_const: stmt.hints.has(.const))

	mut handled_value := false
	// if value is ast.MemberExpr {
	// 	if value.left is ast.IdentExpr {
	// 		module_ident := value.left.value
	// 		if mod := c.facts().modules[module_ident] {
	// 			for mod_stmt in mod.body {
	// 				if mod_stmt is ast.DeclStmt {
	// 					if mod_stmt.ident == value.ident {
	// 						c.expr(mod_stmt.value)
	// 						handled_value = true
	// 						break
	// 					}
	// 				}
	// 			}
	// 		}
	// 	}
	// }

	if !handled_value {
		c.expr(value)
	}

	// :: = const, := = variable
	if symbol.scope == .global {
		c.emit_op_byte(.set_global, u8(symbol.index))
	} else if symbol.scope == .local {
		c.emit_op_byte(.set_local, u8(symbol.index))
	} else {
		panic('(${@FILE_LINE}) unsupported scope ${symbol.scope}')
	}

	mut facts := c.facts()
	if value is ast.FnExpr {
		if value.is_method {
			facts.vm_struct_method_index_set(value.scope_id(), symbol.index)
		}
	} else if value is ast.StructInitExpr {
		ident := value.type_ident

		key := ScopeKey.from_id('${stmt.scope_id}.${ident}')
		type_type, scope := facts.find_type_or_error(ident, key) or {
			panic('(${@FILE_LINE}) could not find type for ${ident}')
		}
		// TODO: implement a types.expect() or { error } ??
		type := type_type as types.Struct
		methods := type.methods
		for method_type in methods {
			skey := '${scope.name}.${ident}.${method_type.ident}'

			global_index := facts.vm_struct_method_index_get(skey)
			struct_name_symbol := c.resolve_var(stmt.ident) or {
				c.error('resolving of "${stmt.ident}" failed: ${err.msg()}', pos: value.pos)
				return
			}
			// the struct instance
			if facts.has_main_fn { // TODO: figure out using type system or scope instead?
				c.emit_op_byte(.get_local, u8(symbol.index))
			} else {
				c.emit_op_byte(.get_global, u8(struct_name_symbol.index))
			}
			c.emit_constant(method_type.ident)
			c.emit_constant(global_index)
			c.emit_op_byte(.member_set, u8(w.MemberType.method))
		}

		// TODO: also make this work (without a main() defined) where struct type is declared *after* use??
		//   v -d dump_source -d trace_facts run cmd/w.v 'fn (s Struct) m1() int { return 42 }; st :: Struct{}; st.f1; println(st.m1()); struct Struct{f1 int};'
	}
}

pub fn (mut c Compiler) struct_decl_stmt(stmt ast.StructDeclStmt) {
	c.define_var(stmt.ident, scope: .struct, is_const: true)
	for field in stmt.fields {
		c.define_var(field.ident, scope: .member, is_const: true)
	}
}

pub fn (mut c Compiler) assert_stmt(stmt ast.AssertStmt) {
	c.expr(stmt.expr)
	c.emit_op(.assert)
}

pub fn (mut c Compiler) print_stmt(stmt ast.PrintStmt) {
	c.expr(stmt.expr)
	c.emit_op(.print)
}

pub fn (mut c Compiler) return_stmt(stmt ast.ReturnStmt) {
	if expr := stmt.expr {
		c.expr(expr)
		c.emit_op(.return_value)
	} else {
		c.emit_op(.return)
	}
}

pub fn (mut c Compiler) for_stmt(stmt ast.ForStmt) {
	patch_from := c.code_end()
	defer {
		// Find any placeholder instructions (which will be .loop_end in the bytecode) and replace them with real jumps.
		// These are typically emitted by `break` statements.
		c.patch_ends(.loop_end, patch_from)
	}
	match stmt.style {
		.for { c.for_stmt_classic(stmt) }
		.while { c.for_stmt_while(stmt) }
		.for_in_range { c.for_stmt_in_range(stmt) }
	}
}

fn (mut c Compiler) for_stmt_in_range(stmt ast.ForStmt) {
	start := stmt.cond or {
		c.error('(${@FILE_LINE}) for in range missing start expression', pos: stmt.pos)
		return
	}

	end := stmt.incr or {
		c.error('(${@FILE_LINE}) for in range missing end expression', pos: stmt.pos)
		return
	}

	c.expr(start)
	symbol := c.define_var(stmt.ident, is_const: false)
	if symbol.scope == .global {
		c.emit_op_byte(.set_global, u8(symbol.index))
	} else {
		c.emit_op_byte(.set_local, u8(symbol.index))
	}

	loop_start_pos := c.code_end()

	// condition n < end
	c.load_symbol(symbol)
	c.expr(end)
	c.emit_op(.lt)
	exit_jump := c.emit_jump(.jump_if_false)
	c.emit_op(.pop) // eat condition bool

	// Body
	c.stmt(stmt.body)

	if c.continues.len > 0 {
		continue_from := c.code_end()
		for continue_pos in c.continues {
			c.patch_jump(continue_pos, continue_from)
		}
	}

	// increment n = n + 1
	c.load_symbol(symbol)
	c.emit_constant(int(1))
	c.emit_op(.add)
	if symbol.scope == .global {
		c.emit_op_byte(.set_global, u8(symbol.index))
	} else {
		c.emit_op_byte(.set_local, u8(symbol.index))
	}

	// Loop back
	c.emit_loop(loop_start_pos)

	// Patch exit
	c.patch_jump(exit_jump, c.code_end())
	c.emit_op(.pop) // eat false condition bool
}

fn (mut c Compiler) for_stmt_while(stmt ast.ForStmt) {
	loop_start_pos := c.code_end()

	mut exit_jump := -1
	if cond := stmt.cond {
		c.expr(cond) // initializer or while-condition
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
	// compile loop body
	c.stmt(stmt.body)

	if c.continues.len > 0 {
		// `continue` statements emits jump positions, patch them here
		continue_from := c.code_end()
		for continue_pos in c.continues {
			c.patch_jump(continue_pos, continue_from)
		}
	}

	c.emit_loop(loop_start_pos)

	c.patch_jump(exit_jump, c.code_end())
	c.emit_op(.pop)
}

fn (mut c Compiler) for_stmt_classic(stmt ast.ForStmt) {
	// initializer
	if init := stmt.init {
		c.stmt(init)
	}

	loop_start_pos := c.code_end()

	// for exit / condition
	mut exit_jump := -1
	if cond := stmt.cond {
		c.expr(cond)
		// Jump out of the loop if the condition is false.
		exit_jump = c.emit_jump(.jump_if_false)
		c.emit_op(.pop) // eat condition result left on the stack.
	}

	c.stmt(stmt.body)

	if c.continues.len > 0 {
		// `continue` statements emits jump positions, patch them here
		continue_from := c.code_end()
		for continue_pos in c.continues {
			c.patch_jump(continue_pos, continue_from)
		}
	}

	// increment
	if incr := stmt.incr {
		c.expr(incr)
		c.emit_op(.pop) // eat increment result left on the stack.
	}

	c.emit_loop(loop_start_pos)

	if exit_jump != -1 {
		c.patch_jump(exit_jump, c.code_end())
		c.emit_op(.pop) // condition
	}
}

pub fn (mut c Compiler) break_stmt(stmt ast.BreakStmt) {
	// TODO: error if break is not inside loop, should be in a CAT check
	// if c.innermost_loop_start == -1 {
	// 	c.error_stmt("can not use 'break' outside of a loop", pos: stmt.pos())
	// 	return
	// }

	// TODO: is stack sanitization as expected???
	// // Discard any locals created inside the loop.
	// for i := c.locals_len - 1; i >= 0 && c.locals[i].depth > c.innermost_loop_scope_depth; i-- {
	// 	c.emit_op(.pop)
	// }

	// Jump to end of current innermost loop.
	c.emit_jump(.loop_end)
}

pub fn (mut c Compiler) continue_stmt(stmt ast.ContinueStmt) {
	// TODO: error if continue is not inside loop, should be in a CAT check
	// if c.innermost_loop_start == -1 {
	// 	c.error_stmt("can not use 'continue' outside of a loop", pos: stmt.pos())
	// 	return
	// }

	// TODO: is stack sanitization as expected???
	// // Discard any locals created inside the loop.
	// for i := c.locals_len - 1; i >= 0 && c.locals[i].depth > c.innermost_loop_scope_depth; i-- {
	// 	c.emit_op(.pop)
	// }

	c.continues << c.emit_jump(.jump)
}
