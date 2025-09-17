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
		else {
			panic('Unimplemented stmt: ${stmt}')
		}
	}
}

pub fn (mut c Compiler) if_stmt(stmt ast.IfStmt) {
	c.expr(stmt.cond)
	// c.emit_op(.pop) // TODO: mimic ast.ExprStmt ... but W should be an ast.Expr... well see how that works out with jumping later on...

	mut jump_if_false_pos := c.emit_jump(.jump_relative_if_false)
	// mut jump_if_false_pos := c.emit_jump(.jump_direct_if_false)

	c.stmt(stmt.body) // "Consequence"

	if c.is_last_op(.pop) {
		c.remove_last_op()
	}

	jump_pos := c.emit_jump(.jump_relative)
	//  mut jump_to := c.i_last_op //+ Chunk.instruction_size(unsafe { OpCode(c.i_last_op) })
	// jump_pos := c.emit_jump(.jump_direct)

	c.patch_relative_jump(jump_if_false_pos)
	// c.patch_direct_jump(jump_if_false_pos, jump_to)

	if stmt_else := stmt.else {
		c.stmt(stmt_else)

		if c.is_last_op(.pop) {
			c.remove_last_op()
		}
	} else {
		c.emit_op(.nil)
		c.emit_op(.pop)
	}
	c.patch_relative_jump(jump_pos)
	// jump_to = c.i_last_op + Chunk.instruction_size(unsafe { OpCode(c.i_last_op) })
	// c.patch_direct_jump(jump_pos, jump_to)
}
