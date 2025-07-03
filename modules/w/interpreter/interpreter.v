module interpreter

import w
import w.ast
// import w.token

pub fn make(config Config) Interpreter {
	p := Interpreter{
		config: config
	}
	return p
}

@[params]
pub struct Config {
pub:
	file string
	// stmt ast.Stmt
}

pub struct Interpreter {
pub:
	config Config
	// mut:
	// 	stmt ast.Stmt
pub mut:
	errors []w.WError
}

pub fn (mut ip Interpreter) evaluate_expr(expr ast.Expr) Value {
	match expr {
		ast.ErrorExpr {
			return ErrorValue{
				value: expr.value.msg()
			}
		}
		ast.IntegerLiteral {
			return IntegerValue{
				value: expr.value.int()
			}
		}
		ast.FloatLiteral {
			return FloatValue{
				value: expr.value.f64()
			}
		}
		ast.StringExpr {
			return StringValue{
				value: expr.value
			}
		}
		ast.IdentExpr {}
		ast.BinaryExpr {
			left_value := ip.evaluate_expr(expr.left)
			return left_value.operator(expr.operator.kind, ip.evaluate_expr(expr.right))
		}
		ast.PrefixExpr {
			return ip.evaluate_expr(expr.right).prefix(expr.operator.kind)
		}
		ast.AssignExpr {}
	}
	return Value(ErrorValue{
		value: 'reached end for ${expr}'
	})
}

pub fn (mut ip Interpreter) evaluate_stmt(stmt ast.Stmt) Value {
	return match stmt {
		ast.ErrorStmt {
			ErrorValue{
				value: stmt.value.msg()
			}
		}
		ast.DeclStmt {
			ip.evaluate_expr(stmt.value)
			// ident    string
			// value    Expr
			// type     Type
			// is_const bool
		}
		ast.BlockStmt {
			ip.evaluate_stmt(stmt.body[0]) // TODO: ouch
		}
		ast.ExprStmt {
			ip.evaluate_expr(stmt.expr)
		}
	}
}
