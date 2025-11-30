module vm

import w
import w.ast
import w.types
import w.facts as _
// import w.token

pub fn (mut c Compiler) stmt(stmt ast.Stmt) {
	match stmt {
		ast.BlockStmt {
			for stm in stmt.body {
				c.stmt(stm)
			}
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
		else {
			panic('(${@FILE_LINE}) unimplemented stmt: ${stmt}')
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
		// else_returns := c.get_last_op() in [OpCode.return, .return_value]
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
	mut value := stmt.value

	symbol := c.define_var(stmt.ident, is_const: stmt.is_const)

	c.expr(value)

	// :: = const, := = variable
	if symbol.scope == .global {
		c.emit_op_byte(.set_global, u8(symbol.index))
	} else if symbol.scope == .local {
		c.emit_op_byte(.set_local, u8(symbol.index))
	} else {
		panic('(${@FILE_LINE}) unsupported scope ${symbol.scope}')
	}

	// dump(stmt)
	// mut facts := c.facts()
	if mut value is ast.FnExpr {
		// if _ := value.receiver {
		// 	// dump(value.scope_key())
		// 	facts.vm_struct_method_index_set(value.scope_key(), symbol.index)
		// }
	} else if mut value is ast.StructInitExpr {
		// NOTE: this solution is a bit *meh* but fairly simple and works.
		// The reason we can not handle this directly in `compile_expr`'s case for StructInitExpr is that the struct
		// instance is not initialized in the VM yet (via the `.struct` + `.set_global` `OpCode`s). So...
		// We redundantly store the whole method (closure) on each struct *instance* as members.
		// Another way to solve it might be to store/transfer the methods (closures) globally
		// once when compiling the `StructDeclStmt` and then issue a `.member_call` that find the correct stored method in
		// the VM somehow. Let's see what happens when receivers are implemented...
		stype := (value.type as types.Struct)
		ident := stype.ident
		// key := Key.from_string('${stmt.scope}.${ident}')
		// obj_opt, scope := facts.find_ident(ident, key)
		// if obj_opt != none {
		// 	// skey :=  '${scope.name}.${ident}'
		// 	// dump(skey)
		// 	methods := stype.methods
		// 	for method_type in methods {
		// 		skey := '${scope.name}.${ident}.${method_type.ident}'
		//
		// 		if _ := facts.unused_fn_exprs[skey] {
		// 			dump('skipping')
		// 			continue
		// 		}
		//
		// 		// dump(skey)
		// 		global_index := facts.vm_struct_method_index_get(skey)
		// 		struct_name_symbol := c.resolve_var(stmt.ident) or {
		// 			c.error('resolving of "${stmt.ident}" failed: ${err.msg()}', pos: value.pos)
		// 			return
		// 		}
		// 		// dump(struct_name_symbol)
		// 		// dump(global_index)
		// 		// c.emit_op_byte(.get_local, u8(symbol.index)) // the struct instance
		// 		c.emit_op_byte(.get_global, u8(struct_name_symbol.index))
		// 		c.emit_constant(method_type.ident)
		// 		c.emit_constant(global_index)
		// 		// c.emit_op_byte(.get_global, u8(global_index))
		// 		c.emit_op_byte(.member_set, u8(w.MemberType.method))
		// 	}
		// } else {
		// 	panic('(${@FILE_LINE}) could not find scope for ${ident}')
		// }

		// TODO: So we need a way to look up the global id of the compiled function (method) instead of facts.get_struct_methods...
		// If we achieve that, this section should not be necessary.
		// Basically we need .member_set .method to register that what it needs to load is a closure from a global index...
		// .. that global index for the closure needs to be retrieved here...
		// dump(value)
		methods := c.facts().get_struct_methods(ident)
		for fn_expr in methods {
			c.emit_op_byte(.get_local, u8(symbol.index)) // the struct instance
			key_ident := fn_expr.ident
			c.emit_constant(key_ident)
			c.expr(fn_expr)
			c.emit_op_byte(.member_set, u8(w.MemberType.method))
		}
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

	if stmt.style == .while {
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

		return
	}

	// if stmt.style == .for {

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
	// TODO: error if break is not inside loop, should be in a checker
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
	// TODO: error if continue is not inside loop, should be in a checker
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
