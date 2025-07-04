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

pub fn (mut ip Interpreter) evaluate(expr ast.Expr) Value {
	match expr {
		ast.ErrorExpr {
			return ErrorValue{
				value: expr.value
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
			left_value := ip.evaluate(expr.left)
			return left_value.operator(expr.operator.kind, ip.evaluate(expr.right))
		}
		ast.PrefixExpr {
			return ip.evaluate(expr.right).prefix(expr.operator.kind)
		}
		ast.AssignExpr {}
	}
	return Value(ErrorValue{
		value: w.WError{
			text: 'reached end for ${expr}'
		}
	})
}

pub fn (mut ip Interpreter) execute(stmt ast.Stmt) {
	match stmt {
		ast.ErrorStmt {
			ErrorValue{
				value: stmt.value
			}
		}
		ast.DeclStmt {
			ip.evaluate(stmt.value)
			// ident    string
			// value    Expr
			// type     Type
			// is_const bool
		}
		ast.BlockStmt {
			for stm in stmt.body {
				ip.execute(stm)
			}
		}
		ast.PrintStmt {
			println(ip.evaluate(stmt.expr).string())
		}
		ast.ExprStmt {
			ip.evaluate(stmt.expr)
		}
	}
}
