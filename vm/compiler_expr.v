module vm

// import w
import w.ast
import w.token { Token }

pub fn (mut c Compiler) expr(expr ast.Expr) {
	match expr {
		ast.PrefixExpr {
			c.expr(expr.right)
			if expr.operator.kind == .dash {
				c.emit_op(.negate)
			} else if expr.operator.kind == .not {
				c.emit_op(.not)
			} else {
				c.error('only "-" and "!" allowed in front of expressions', pos: expr.operator.pos())
			}
		}
		ast.GroupExpr {
			c.expr(expr.expr)
		}
		ast.BinaryExpr {
			c.expr(expr.left)
			c.expr(expr.right)
			c.operator(expr.operator)
		}
		ast.IntegerLitExpr {
			value := expr.value.int()
			c.emit_constant(value, pos: expr.pos)
		}
		ast.FloatLitExpr {
			value := expr.value.f64()
			c.emit_constant(value, pos: expr.pos)
		}
		ast.BoolLitExpr {
			value := expr.value
			if value == true {
				c.emit_op(.true)
			} else {
				c.emit_op(.false)
			}
		}
		ast.IdentExpr {
			var_ident := expr.value
			symbol := c.resolve_var(var_ident) or {
				c.error(err.msg(), pos: expr.pos)
				return
			}
			assert symbol.index >= 0 && symbol.index <= 255, 'invalid symbol.index'
			c.emit_op_byte(.get_global, u8(symbol.index))
		}
		else {
			panic('Unimplemented expr: ${expr}')
		}
	}
}

pub fn (mut c Compiler) operator(tok Token) {
	match tok.kind {
		.plus {
			c.emit_op(.add)
		}
		.dash {
			c.emit_op(.subtract)
		}
		.star {
			c.emit_op(.multiply)
		}
		.slash {
			c.emit_op(.divide)
		}
		.eq {
			c.emit_op(.eq)
		}
		.ne {
			c.emit_op(.eq)
			c.emit_op(.not)
		}
		.lt {
			c.emit_op(.lt)
		}
		.le {
			// TODO: can be optimized by having only 1 op for this
			c.emit_op(.gt)
			c.emit_op(.not)
		}
		.gt {
			c.emit_op(.gt)
		}
		.ge {
			// TODO: can be optimized by having only 1 op for this
			c.emit_op(.lt)
			c.emit_op(.not)
		}
		.not {
			c.emit_op(.not)
		}
		else {
			panic('Unexpected operator token kind: "${tok.kind}"')
		}
	}
}

fn test_t() {
	panic('Oooof')
}
