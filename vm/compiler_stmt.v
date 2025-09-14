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
		else {
			panic('Unimplemented stmt: ${stmt}')
		}
	}
}
