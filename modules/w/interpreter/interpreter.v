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
	scope &Scope = unsafe { nil }
pub mut:
	errors []w.WError
}

@[params]
pub struct ErrorConfig {
	pos     w.Pos
	details w.Details
}

pub fn (mut ip Interpreter) push_scope() {
	ip.scope = new_scope(ip.scope)
}

pub fn (mut ip Interpreter) pop_scope() {
	if ip.scope == unsafe { nil } {
		return
	}
	mut child := ip.scope.parent
	unsafe { free(ip.scope) }
	ip.scope = child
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

pub fn (mut ip Interpreter) evaluate(expr ast.Expr) Var {
	match expr {
		ast.ErrorExpr {
			return ErrorVar{
				value: expr.value
			}
		}
		ast.IntegerLitExpr {
			return IntegerVar{
				value: expr.value.int()
			}
		}
		ast.FloatLitExpr {
			return FloatVar{
				value: expr.value.f64()
			}
		}
		ast.StringExpr {
			return StringVar{
				value: expr.value
			}
		}
		ast.IdentExpr {
			var := ip.scope.get(expr.value) or {
				ip.error('(${@FILE_LINE}) undeclared variable "${expr.value}"', pos: expr.pos)
				return Var(ErrorVar{
					value: ip.last_error()
				})
			}
			return IdentVar{
				name:  expr.value
				value: var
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
			ip.assign_var(expr)
			return VoidVar{}
		}
	}

	ip.error('(${@FILE_LINE}) reached end for ${expr}', pos: expr.pos)
	return Var(ErrorVar{
		value: ip.last_error()
	})
}

pub fn (mut ip Interpreter) declare_var(stmt ast.DeclStmt) {
	ident := stmt.ident
	value := ip.evaluate(stmt.value)
	// ident    string
	// value    Expr
	// type     Type
	// is_const bool
	if _ := ip.scope.get_scope(ident) {
		ip.error('(${@FILE_LINE}) can not redeclare variable "${ident}"', pos: stmt.pos)
		// return Var(ErrorVar{
		// 	value: ip.last_error()
		// })
	}
	// eprintln('declaring ${ident} = ${value}')
	ip.scope.set(ident, value)
}

pub fn (mut ip Interpreter) assign_var(stmt ast.AssignExpr) {
	ident_var := ip.evaluate(stmt.left)
	// dump(stmt.left)
	// dump(ident_var)
	if ident_var is IdentVar {
		mut scope := ip.scope.get_scope(ident_var.name) or {
			ip.error('(${@FILE_LINE}) can not assign to undeclared variable "${ident_var.name}"',
				pos: stmt.pos
			)
			return
		}
		value := ip.evaluate(stmt.right)

		// eprintln('assigning ${ident_var.name} = ${value}')
		scope.set(ident_var.name, value)
	} else {
		ip.error('(${@FILE_LINE}) can not assign to variable at stmt.left "${stmt.left}"',
			pos: stmt.pos
		)
	}
	// pos:      tok_operator.pos()
	// left:     left
	// operator: tok_operator
	// right:    right
}

pub fn (mut ip Interpreter) execute(stmt ast.Stmt) {
	match stmt {
		ast.ErrorStmt {
			ErrorVar{
				value: stmt.value
			}
		}
		ast.DeclStmt {
			ip.declare_var(stmt)
		}
		ast.BlockStmt {
			ip.push_scope()
			for stm in stmt.body {
				ip.execute(stm)
			}
			ip.pop_scope()
		}
		ast.PrintStmt {
			println(ip.evaluate(stmt.expr).string())
		}
		ast.ExprStmt {
			ip.evaluate(stmt.expr)
		}
	}
}
