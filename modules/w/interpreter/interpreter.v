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
mut:
	// 	stmt ast.Stmt
	vars map[string]Value
pub mut:
	errors []w.WError
}

@[params]
pub struct ErrorConfig {
	pos     w.Pos
	details w.Details
}

pub fn (mut ip Interpreter) error(msg string, error_config ErrorConfig) {
	details := error_config.details
	mut text := msg
	ip.errors << w.WError{
		text:     text
		location: w.Location{
			path: if ip.config.file != '' { ip.config.file } else { 'memory.w' }
			pos:  error_config.pos
		}
		details:  details
	}
}

pub fn (ip &Interpreter) last_error() w.WError {
	return ip.errors[ip.errors.len - 1]
}

pub fn (mut ip Interpreter) evaluate(expr ast.Expr) Value {
	match expr {
		ast.ErrorExpr {
			return ErrorValue{
				value: expr.value
			}
		}
		ast.IntegerLitExpr {
			return IntegerValue{
				value: expr.value.int()
			}
		}
		ast.FloatLitExpr {
			return FloatValue{
				value: expr.value.f64()
			}
		}
		ast.StringExpr {
			return StringValue{
				value: expr.value
			}
		}
		ast.IdentExpr {
			return ip.vars[expr.value] or {
				ip.error('(${@FILE_LINE}) undeclared variable "${expr.value}"', pos: expr.pos)
				Value(ErrorValue{
					value: ip.last_error()
				})
			}
		}
		ast.BinaryExpr {
			left_value := ip.evaluate(expr.left)
			return left_value.operator(expr.operator.kind, ip.evaluate(expr.right))
		}
		ast.PrefixExpr {
			return ip.evaluate(expr.right).prefix(expr.operator.kind)
		}
		ast.AssignExpr {
			//    return ip.vars[expr.value] or {
			// 	Value(ErrorValue{
			// 		value: w.WError{
			// 			text:     '(${@FILE_LINE}) undeclared variable "${expr.value}"'
			// 			location: w.Location{
			// 				path: ip.config.file
			// 			}
			// 		}
			// 	})
			// }
		}
	}

	ip.error('(${@FILE_LINE}) reached end for ${expr}', pos: expr.pos)
	return Value(ErrorValue{
		value: ip.last_error()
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
			value := ip.evaluate(stmt.value)
			ip.vars[stmt.ident] = value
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
