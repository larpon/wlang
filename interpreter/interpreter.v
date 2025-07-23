module interpreter

import w
import w.ast
import w.util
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
	file   string
	source []u8
}

pub struct Interpreter {
pub:
	config Config
mut:
	// 	stmt ast.Stmt
	scope &Scope = new_scope(unsafe { nil }) // NOTE: these scopes are probably leaking...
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

pub fn (mut ip Interpreter) error_var(msg string, error_config ErrorConfig) ErrorVar {
	ip.error(msg, error_config)
	return ErrorVar{
		value: ip.last_error()
	}
}

pub fn (mut ip Interpreter) error(msg string, error_config ErrorConfig) {
	details := error_config.details
	mut text := msg
	if ip.config.source.len > 0 {
		// TODO: yuk-sauce but good enough for now
		source := ip.config.source
		pos := error_config.pos
		// NOTE: pos.index == start of token
		mut index_of_eol_above := util.index(source, `\n`, pos.index, -1)
		if index_of_eol_above < 0 {
			index_of_eol_above = 0
		}
		mut index_of_start_above := util.index(source, `\n`, index_of_eol_above, -1) - 1
		excerpt_before := source#[index_of_start_above..index_of_eol_above].clone()

		mut index_of_eol := util.index(source, `\n`, pos.index, 1)
		excerpt_mid := source#[index_of_eol_above..index_of_eol].clone()

		mut index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
		excerpt_after := source#[index_of_eol..index_of_eol_below].clone()
		mut excerpt := ''
		if excerpt_before.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_before.data) }
		}
		if excerpt_mid.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_mid.data) }
			excerpt_underline := ' '.repeat(pos.index - 1 - index_of_eol_above) +
				'~'.repeat(pos.len)
			excerpt += '\n' + excerpt_underline
		}
		if excerpt_after.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_after.data) }
		}
		text += '\n' + excerpt
	}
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
		ast.BoolLitExpr {
			return BoolVar{
				value: expr.value
			}
		}
		ast.IntegerLitExpr {
			return IntVar{
				value: expr.value.int()
			}
		}
		ast.FloatLitExpr {
			return Float64Var{
				value: expr.value.f64()
			}
		}
		ast.StringExpr {
			return StringVar{
				value: expr.value
			}
		}
		ast.IdentExpr {
			var := ip.scope.get_var(expr.value) or {
				return ip.error_var('(${@FILE_LINE}) undeclared identifier "${expr.value}"',
					pos: expr.pos
				)
			}
			return IdentVar{
				name:  expr.value
				value: var
			}
		}
		ast.BinaryExpr {
			return ip.operator(ip.evaluate(expr.left), expr.operator.kind, ip.evaluate(expr.right)) or {
				return ip.error_var('${err.msg()}', pos: expr.pos)
			}
		}
		ast.PrefixExpr {
			return ip.evaluate(expr.right).prefix(expr.operator.kind) or {
				return ip.error_var('${err.msg()}', pos: expr.pos)
			}
		}
		ast.AssignExpr {
			ip.assign_expr(expr)
			return VoidVar{}
		}
		ast.CallExpr {
			return ip.call_expr(expr)
		}
	}

	return ip.error_var('(${@FILE_LINE}) reached end for ${expr}', pos: expr.pos)
}

pub fn (mut ip Interpreter) execute(stmt ast.Stmt) Var {
	match stmt {
		ast.ErrorStmt {
			ip.error('(${@FILE_LINE}) an error occurred "${stmt.value}"', pos: stmt.pos)
		}
		ast.AssertStmt {
			ip.assert_stmt(stmt)
		}
		ast.PrintStmt {
			println(ip.evaluate(stmt.expr).string())
		}
		ast.ExprStmt {
			return ip.evaluate(stmt.expr)
		}
		ast.DeclStmt {
			ip.decl_stmt(stmt)
		}
		ast.BlockStmt {
			ip.push_scope()
			for stm in stmt.body {
				var := ip.execute(stm)
				match var {
					ContinueVar, ReturnVar, BreakVar {
						ip.pop_scope()
						return var
					}
					else {}
				}
			}
			ip.pop_scope()
		}
		ast.IfStmt {
			return ip.if_stmt(stmt)
		}
		ast.ForStmt {
			return ip.for_stmt(stmt)
		}
		ast.BreakStmt {
			return ip.break_stmt(stmt)
		}
		ast.ContinueStmt {
			return ip.continue_stmt(stmt)
		}
		ast.ReturnStmt {
			return ip.return_stmt(stmt)
		}
		ast.FnDeclStmt {
			ip.fn_decl_stmt(stmt)
		}
	}
	return VoidVar{}
}

pub fn (mut ip Interpreter) decl_stmt(stmt ast.DeclStmt) {
	ident := stmt.ident
	value := ip.evaluate(stmt.value)
	if _ := ip.scope.get_scope(ident) {
		ip.error('(${@FILE_LINE}) can not redeclare variable "${ident}"', pos: stmt.pos)
		return
	}
	ip.scope.set_var(ident, value)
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
				value = ip.operator(ident_var.value, .plus, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.dash_assign { // -=
				value = ip.operator(ident_var.value, .dash, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.star_assign { // *=
				value = ip.operator(ident_var.value, .star, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.slash_assign { // /=
				value = ip.operator(ident_var.value, .slash, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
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

		scope.set_var(ident_var.name, value)
	} else {
		ip.error('(${@FILE_LINE}) can not assign to variable',
			pos: expr.pos
		)
		return
	}
}

pub fn (mut ip Interpreter) assert_stmt(stmt ast.AssertStmt) {
	var := ip.evaluate(stmt.expr)
	if var is BoolVar {
		if !var.value {
			ip.error('(${@FILE_LINE}) assert failed', pos: stmt.pos)
			return
		}
	} else {
		if var is ErrorVar {
			ip.error('(${@FILE_LINE}) ${var.value.text}') // TODO: find out if this produces double output??
			return
		}
		eprintln('(${@FILE_LINE}) TODO this should not happen...')
	}
}

pub fn (mut ip Interpreter) if_stmt(stmt ast.IfStmt) Var {
	var := ip.evaluate(stmt.expr)
	if var is BoolVar {
		if var.value {
			return ip.execute(stmt.stmt)
		} else {
			if else_stmt := stmt.else {
				return ip.execute(else_stmt)
			}
		}
	}
	return var
}

pub fn (mut ip Interpreter) for_stmt(stmt ast.ForStmt) Var {
	if stmt_initializer := stmt.stmt_initializer {
		ip.execute(stmt_initializer)
	}
	ip.push_scope()
	mut scope := ip.scope
	for {
		if expr_condition := stmt.expr_condition {
			var := ip.evaluate(expr_condition)
			if var.eq_v(false) {
				break
			}
		}

		var := ip.execute(stmt.stmt)
		if var is BreakVar {
			break
		}

		if expr_increment := stmt.expr_increment {
			ip.evaluate(expr_increment)
		}

		if var is ContinueVar {
			continue
		}
		if var is ReturnVar {
			ip.pop_scope()
			return var
		}
	}
	ip.pop_scope()
	return VoidVar{}
}

pub fn (mut ip Interpreter) break_stmt(stmt ast.BreakStmt) Var {
	return BreakVar{}
}

pub fn (mut ip Interpreter) continue_stmt(stmt ast.ContinueStmt) Var {
	return ContinueVar{}
}

pub fn (mut ip Interpreter) return_stmt(stmt ast.ReturnStmt) Var {
	if expr := stmt.expr {
		val := ip.evaluate(expr)
		// dump(val)
		return ReturnVar{
			value: val
		}
	}
	return ReturnVar{
		value: VoidVar{}
	}
}

pub fn (mut ip Interpreter) fn_decl_stmt(stmt ast.FnDeclStmt) {
	ip.scope.set_var(stmt.ident, FnVar{
		name:  stmt.ident
		value: stmt
	})
}

pub fn (mut ip Interpreter) call_expr(expr ast.CallExpr) Var {
	pos := expr.pos
	ident_var := ip.evaluate(expr.caller)
	mut return_var := Var(VoidVar{})
	if ident_var is IdentVar {
		fn_var := ident_var.value
		if fn_var is FnVar {
			fn_decl_stmt := fn_var.value
			if expr.args.len != fn_decl_stmt.params.len {
				return ip.error_var('(${@FILE_LINE}) expected ${expr.args.len} args but there was passed ${fn_decl_stmt.params.len} instead',
					pos: pos
				)
			}
			ip.push_scope()

			for i, arg in expr.args {
				param := fn_decl_stmt.params[i]
				ip.scope.set_var(param.ident, ip.evaluate(arg))
			}
			if body := fn_decl_stmt.body {
				return_var = ip.execute(body)
			}
			ip.pop_scope()
		} else {
			return ip.error_var('(${@FILE_LINE}) expected type FnVar as value of ident.value, found "${typeof(fn_var).name}" instead',
				pos: pos
			)
		}
	} else {
		return ip.error_var('(${@FILE_LINE}) expected type IdentVar of caller found "${typeof(ident_var).name}" instead',
			pos: pos
		)
	}

	return return_var
}
