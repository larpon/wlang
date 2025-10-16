module vm

// import w
import w.ast
// import w.token

pub fn (mut c Compiler) stmt(stmt ast.Stmt) {
	match stmt {
		ast.BlockStmt {
			// TODO: scope handling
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
		ast.DeclStmt {
			c.decl_stmt(stmt)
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

	if_false_jump_pos := c.emit_jump(.jump_direct_if_false) // when `if` expr is `false` jump to this position

	c.stmt(stmt.body) // "Consequence" -> if { <consequence> }

	if_returns := c.get_last_op() in [OpCode.return, .return_value] // TODO: these can be optimized, const list...

	if c.is_last_op(.pop) {
		c.remove_last_op()
	}

	has_elseif := stmt.elseif.len > 0
	has_else := stmt.else != none

	mut exits := []int{cap: stmt.elseif.len + 1} // TODO: this can be optimized, move to Compiler struct and clear each time before use instead of new allocations here...
	if if_returns {
		c.emit_jump(.code_end)
	} else {
		exits << c.emit_jump(.jump_direct) // when `if` is done executing it's body go to this position
	}
	mut elseif_false_jump_pos := -1
	if has_elseif {
		c.patch_direct_jump(if_false_jump_pos, c.code_end()) // if top `if` expr is `false` it should go here.
		for stmt_elif in stmt.elseif {
			if elseif_false_jump_pos > -1 {
				c.patch_direct_jump(elseif_false_jump_pos, c.code_end()) // if top `if`` expr is `false` it should go here.
			}
			c.expr(stmt_elif.cond)

			elseif_false_jump_pos = c.emit_jump(.jump_direct_if_false) // if this `elseif` is false it should go here.

			c.stmt(stmt_elif.body) // "Consequence" -> else if { <consequence> }
			elseif_returns := c.get_last_op() in [OpCode.return, .return_value] // TODO: these can be optimized, const list...

			if c.is_last_op(.pop) {
				c.remove_last_op()
			}

			if elseif_returns {
				c.emit_jump(.code_end)
			} else {
				exits << c.emit_jump(.jump_direct)
			}
		}
	}

	if stmt_else := stmt.else {
		if has_elseif {
			if elseif_false_jump_pos > -1 {
				c.patch_direct_jump(elseif_false_jump_pos, c.code_end()) // if last `else if`` expr is `false` it should go here.
			}
		} else {
			c.patch_direct_jump(if_false_jump_pos, c.code_end()) // if top `if` expr is `false` it should go here.
		}
		c.stmt(stmt_else) // "Alternative" -> else { <alternative> }
		// else_returns := c.get_last_op() in [OpCode.return, .return_value]
		if c.is_last_op(.pop) {
			c.remove_last_op()
		}
	} else {
		c.emit_op(.nil)
		if elseif_false_jump_pos > -1 {
			c.patch_direct_jump(elseif_false_jump_pos, c.code_end()) // if top `if`` expr is `false` it should go here.
		}
	}

	after_else_pos := c.code_end()

	if !has_elseif && !has_else {
		c.patch_direct_jump(if_false_jump_pos, after_else_pos) // if top `if` expr is `false` it should go here.
	}
	// else {
	for exit_pos in exits {
		c.patch_direct_jump(exit_pos, after_else_pos)
	}
	//}
}

pub fn (mut c Compiler) decl_stmt(stmt ast.DeclStmt) {
	$if trace_compiler ? {
		eprintln('> (${ptr_str(c)}) ${@FN} "${stmt.ident}"')
		defer { eprintln('< (${ptr_str(c)}) ${@FN} "${stmt.ident}"') }
	}
	mut value := stmt.value

	// NOTE: Carry over the variable name to be the also the function's ident/name.
	if value is ast.FnExpr {
		value = ast.FnExpr{
			...value as ast.FnExpr
			ident: stmt.ident
		}
	}
	symbol := c.define_var(stmt.ident, is_const: stmt.is_const) or {
		c.error('(${@FILE_LINE}) failed defining const variable: ${err.msg()}', pos: stmt.pos)
		return
	}

	c.expr(value)
	// :: = const, := = variable
	if symbol.scope == .global {
		c.emit_op_byte(.set_global, u8(symbol.index))
	} else if symbol.scope == .local {
		c.emit_op_byte(.set_local, u8(symbol.index))
	} else {
		panic('unsupported scope ${symbol.scope}')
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
