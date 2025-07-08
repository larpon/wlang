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
			ip.assign_expr(expr)
			return VoidVar{}
		}
	}

	ip.error('(${@FILE_LINE}) reached end for ${expr}', pos: expr.pos)
	return Var(ErrorVar{
		value: ip.last_error()
	})
}

pub fn (mut ip Interpreter) decl_stmt(stmt ast.DeclStmt) {
	ident := stmt.ident
	value := ip.evaluate(stmt.value)
	if _ := ip.scope.get_scope(ident) {
		ip.error('(${@FILE_LINE}) can not redeclare variable "${ident}"', pos: stmt.pos)
		return
	}
	ip.scope.set(ident, value)
	// TODO: transfer const info along here so scope.set can use it later
}

pub fn (mut ip Interpreter) assign_expr(expr ast.AssignExpr) {
	ident_var := ip.evaluate(expr.left)
	if ident_var is IdentVar {
		mut scope := ip.scope.get_scope(ident_var.name) or {
			ip.error('(${@FILE_LINE}) can not assign to undeclared variable "${ident_var.name}"',
				pos: expr.pos
			)
			return
		}

		mut value := Var{}
		match expr.operator.kind {
			.plus_assign { // +=
				value = ident_var.value.operator(.plus, ip.evaluate(expr.right))
			}
			.dash_assign { // -=
				value = ident_var.value.operator(.dash, ip.evaluate(expr.right))
			}
			.star_assign { // *=
				value = ident_var.value.operator(.star, ip.evaluate(expr.right))
			}
			.slash_assign { // /=
				value = ident_var.value.operator(.slash, ip.evaluate(expr.right))
			}
			.assign {
				value = ip.evaluate(expr.right)
			}
			else {
				ip.error('(${@FILE_LINE}) unsupported operator "${expr.operator.kind}" for assign expr',
					pos: expr.pos
				)
				return
			}
		}

		scope.set(ident_var.name, value)
	} else {
		ip.error('(${@FILE_LINE}) can not assign to variable',
			pos: expr.pos
		)
		return
	}
}

pub fn (mut ip Interpreter) execute(stmt ast.Stmt) {
	match stmt {
		ast.ErrorStmt {
			ErrorVar{
				value: stmt.value
			}
		}
		ast.DeclStmt {
			ip.decl_stmt(stmt)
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
