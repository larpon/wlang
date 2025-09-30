module interpreter_v1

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
	env &Env = new_env(unsafe { nil }) // NOTE: these envs are probably leaking...
pub mut:
	errors []w.WError
}

@[params]
pub struct ErrorConfig {
	pos     w.Pos
	details w.Details
}

pub fn (mut ip Interpreter) push_env() {
	ip.env = new_env(ip.env)
	$if debug_env ? {
		eprintln('> env ${ptr_str(ip.env)} pushed')
	}
}

pub fn (mut ip Interpreter) pop_env() {
	if ip.env == unsafe { nil } {
		return
	}
	mut child := ip.env.parent
	$if debug_env ? {
		eprintln('> env ${ptr_str(ip.env)} popped')
	}
	unsafe { free(ip.env) }
	if child != unsafe { nil } {
		$if debug_env ? {
			eprintln('> env replaced with "${ptr_str(child)}"')
		}
		ip.env = child
	}
}

pub fn (mut ip Interpreter) error_val(msg string, error_config ErrorConfig) ErrorVal {
	ip.error(msg, error_config)
	return ErrorVal{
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
		mut index_of_eol_above := util.index(source, `\n`, pos.index, -1) + 1
		if index_of_eol_above < 0 {
			index_of_eol_above = 0
		}
		mut index_of_start_above := util.index(source, `\n`, index_of_eol_above, -1) - 1
		excerpt_before := source#[index_of_start_above..index_of_eol_above].clone()

		mut index_of_eol := util.index(source, `\n`, pos.index, 1)
		if index_of_eol < 0 {
			index_of_eol = source.len
		}
		excerpt_mid := source#[index_of_eol_above..index_of_eol].clone()

		mut index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
		excerpt_after := source#[index_of_eol..index_of_eol_below].clone()
		mut excerpt := ''
		if excerpt_before.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_before.data) }
		}
		if excerpt_mid.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_mid.data) }
			excerpt_underline := ' '.repeat(pos.index - index_of_eol_above) + '~'.repeat(pos.len)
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
			path: if ip.config.file != '' { ip.config.file } else { '<memory>' }
			pos:  error_config.pos
		}
		details:  details
	}
}

pub fn (ip &Interpreter) last_error() w.WError {
	return ip.errors[ip.errors.len - 1]
}

pub fn (mut ip Interpreter) evaluate(expr ast.Expr) Val {
	match expr {
		ast.ErrorExpr {
			return ErrorVal{
				value: expr.value
			}
		}
		ast.BoolLitExpr {
			return BoolVal{
				value: expr.value
			}
		}
		ast.IntegerLitExpr {
			return IntVal{
				value: expr.value.int()
			}
		}
		ast.FloatLitExpr {
			return Float64Val{
				value: expr.value.f64()
			}
		}
		ast.StringExpr {
			return StringVal{
				value: expr.value
			}
		}
		ast.IdentExpr {
			var := ip.env.lookup_val(expr.value) or {
				return ip.error_val('(${@FILE_LINE}) undeclared identifier ${err.msg()}',
					pos: expr.pos
				)
			}
			return IdentVal{
				name:  expr.value
				value: var
			}
		}
		ast.InfixExpr {
			// TODO: clean up these places where code is reusable and just copy-pasta
			if expr.left is ast.MemberExpr {
				ident_val := ip.evaluate(expr.left)
				if ident_val is StructVal {
					ip.env.find_env_from_ident(ident_val.name) or {
						return ip.error_val('(${@FILE_LINE}) can not assign to undeclared struct variable "${ident_val.name}"',
							pos: expr.pos
						)
					}
					// dump(expr)
					// dump(ident_val.name)
					// dump(ident_val.ident)
					// dump(values)
					member_expr := expr.left as ast.MemberExpr
					field := member_expr.ident
					mut values := unsafe { ident_val.values }
					mut value := values[field] or {
						ip.error_val('(${@FILE_LINE}) "${field}" not a member of ${ident_val.ident}',
							pos: member_expr.pos
						)
					}
					return ip.operator(value, expr.operator.kind, ip.evaluate(expr.right)) or {
						return ip.error_val('${err.msg()}', pos: expr.pos)
					}
				}
			}
			return ip.operator(ip.evaluate(expr.left), expr.operator.kind, ip.evaluate(expr.right)) or {
				return ip.error_val('${err.msg()}', pos: expr.pos)
			}
		}
		ast.PrefixExpr {
			return ip.evaluate(expr.right).prefix(expr.operator.kind) or {
				return ip.error_val('${err.msg()}', pos: expr.pos)
			}
		}
		ast.AssignExpr {
			ip.assign_expr(expr)
			return VoidVal{}
		}
		ast.CallExpr {
			return ip.call_expr(expr)
		}
		ast.MemberExpr {
			return ip.member_expr(expr)
		}
		ast.GroupExpr {
			return ip.group_expr(expr)
		}
		ast.FnExpr {
			return ip.error_val('(${@FILE_LINE}) can not evaluate a function expression',
				pos: expr.pos
			)
			// return ip.call_anon_fn_expr(expr)
		}
		else {
			ip.error_val('TODO ${expr} not implemented', pos: expr.pos)
		}
	}

	return ip.error_val('(${@FILE_LINE}) reached end for ${expr}', pos: expr.pos)
}

// pub fn (mut ip Interpreter) eval(stmt ast.Stmt) Val {
//   return ip.execute(stmt).unwrap()
// }

pub fn (mut ip Interpreter) interpret(statement ast.Stmt) Val {
	mut stmt := statement
	if mut stmt is ast.BlockStmt {
		// TODO: this is just a temporary hack to fire the main function
		mut has_main_call := false
		mut has_main_fn := false
		for top_level_stmt in stmt.body {
			if !has_main_fn {
				if top_level_stmt is ast.FnDeclStmt {
					has_main_fn = top_level_stmt.ident == 'main'
				}
			} else if top_level_stmt is ast.ExprStmt {
				expr := top_level_stmt.expr
				if expr is ast.CallExpr {
					callee := expr.callee
					if callee is ast.IdentExpr {
						if callee.value == 'main' {
							has_main_call = true
						}
					}
				}
			}
		}
		if has_main_fn && !has_main_call {
			stmt.body << ast.Stmt(ast.ExprStmt{
				expr: ast.Expr(ast.CallExpr{
					callee: ast.Expr(ast.IdentExpr{
						value: 'main'
					})
				})
			})
		}
	}

	val := ip.execute(stmt).unwrap()
	return val
}

pub fn (mut ip Interpreter) execute(stmt ast.Stmt) Val {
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
			ip.push_env()
			if r := ip.block_stmt(stmt, ip.env) {
				return r
			}
			ip.pop_env()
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
		ast.StructDeclStmt {
			ip.struct_decl_stmt(stmt)
		}
		else {
			ip.error_val('${stmt} not implemented', pos: stmt.pos)
		}
	}
	return VoidVal{}
}

// fn_expr_transfer_captures transfer any variable captures to the parent env.
pub fn (mut ip Interpreter) fn_expr_transfer_captures(fn_expr ast.FnExpr) ! {
	// TODO: is this correct?? maybe they should be in some more controlled/dedicated capture map/env??
	// Transfer captures to parent env
	for captured_ident in fn_expr.captures {
		val := ip.env.get_val(captured_ident) or {
			return error('(${@FILE_LINE}) could not find captured variable: ${err.msg()}')
		}
		// dump(val)
		mut p := ip.env.parent
		if p != unsafe { nil } {
			$if debug_env ? {
				eprintln('> env ${ptr_str(p)} transferring "${captured_ident}"...')
			}
			p.set_val(captured_ident, val)
		} else {
			return error('(${@FILE_LINE}) could not transfer captured variable "${captured_ident}"')
		}
	}
}

pub fn (mut ip Interpreter) decl_stmt(stmt ast.DeclStmt) {
	ident := stmt.ident
	if _ := ip.env.lookup_val(ident) {
		ip.error('(${@FILE_LINE}) can not redeclare variable "${ident}"', pos: stmt.pos)
		return
	}

	if stmt.value is ast.FnExpr {
		fn_expr := stmt.value
		ip.fn_expr_transfer_captures(fn_expr) or {
			ip.error('(${@FILE_LINE}) ${err.msg()}', pos: fn_expr.pos)
		}
		ip.env.set_val(ident, FnVal{
			name:  ident
			value: fn_expr.to_stmt() as ast.FnDeclStmt
		},
			is_const: stmt.is_const
		)
		return
	}
	if stmt.value is ast.MemberExpr {
		member_expr := stmt.value
		method_name := member_expr.ident

		left_val := ip.evaluate(member_expr.left).unwrap()

		if left_val is StructVal {
			// dump(member_expr)
			// dump(method_name)
			// dump(left_val)
			// dump(left_val.name)

			struct_method_name := left_val.ident + '.' + method_name
			pos := stmt.pos
			lookup_val := ip.env.lookup_val(struct_method_name) or {
				if field_val := left_val.values[method_name] {
					ip.env.set_val(ident, field_val, is_const: stmt.is_const)
					return
				}
				ip.error('(${@FILE_LINE}) could not look up method "${struct_method_name}": ${err.msg()}',
					pos: pos
				)
				return
			}
			fn_val := lookup_val as FnVal
			// dump(fn_val)

			fn_decl_stmt := fn_val.value
			// TODO: this is a not nice hack to get `f := s.method; f()` working...
			// mut captures := []string{} // TODO: captures should hold values instead of above?? or be env pointers?
			mut env := new_env(unsafe { nil })
			if receiver := fn_decl_stmt.receiver {
				env.set_val(receiver.name, left_val)
			}
			ip.env.set_val(ident, FnVal{
				...fn_val
				env: env
			},
				is_const: stmt.is_const
			)
			return
		}
		return
	}
	if stmt.type is ast.PrimitiveType {
		if stmt.type.type == .struct {
			ident_expr := stmt.value as ast.IdentExpr
			struct_decl_val := ip.env.lookup_val(ident_expr.value) or {
				ip.error_val('(${@FILE_LINE}) undeclared identifier ${err.msg()}',
					pos: stmt.pos
				)
			}
			if struct_decl_val is StructDeclVal {
				struct_decl_stmt := struct_decl_val.value

				// dump(struct_decl_stmt)
				mut struct_field_values := map[string]Val{}
				for field in struct_decl_stmt.fields {
					struct_field_values[field.ident] = ip.ast_type_struct_init_value(field.type)
				}
				ip.env.set_val(ident, StructVal{
					name:   ident
					ident:  struct_decl_stmt.ident
					values: struct_field_values
				},
					is_const: stmt.is_const
				)
				return
			}
			ip.error_val('(${@FILE_LINE}) expected StructDeclVal at this point',
				pos: stmt.pos
			)
		}
	}
	value := ip.evaluate(stmt.value)
	if value is ErrorVal {
		return
	}
	ip.env.set_val(ident, value.unwrap(), is_const: stmt.is_const)
}

pub fn (mut ip Interpreter) block_stmt(stmt ast.BlockStmt, env &Env) ?Val {
	previous_env := ip.env
	defer {
		ip.env = previous_env
		$if debug_env ? {
			eprintln('> env ${ptr_str(ip.env)} restored')
		}
	}
	unsafe {
		ip.env = env
		$if debug_env ? {
			eprintln('> env ${ptr_str(ip.env)} current')
		}
	}
	for stm in stmt.body {
		var := ip.execute(stm)
		match var {
			ContinueVal, BreakVal, ReturnVal {
				return var
			}
			else {}
		}
	}
	return none
}

pub fn (mut ip Interpreter) assign_expr(expr ast.AssignExpr) {
	ident_val := ip.evaluate(expr.left)
	// dump(expr)
	if ident_val is StructVal {
		mut env := ip.env.find_env_from_ident(ident_val.name) or {
			ip.error('(${@FILE_LINE}) can not assign to undeclared struct variable "${ident_val.name}"',
				pos: expr.pos
			)
			return
		}
		// dump(expr)
		// dump(ident_val.name)
		// dump(ident_val.ident)
		// dump(values)
		// TODO: clean up these places where code is reusable and just copy-pasta
		member_expr := expr.left as ast.MemberExpr
		field := member_expr.ident
		mut values := unsafe { ident_val.values }
		mut value := values[field] or {
			ip.error_val('(${@FILE_LINE}) "${field}" not a member of ${ident_val.ident}',
				pos: member_expr.pos
			)
		}
		match expr.operator.kind {
			.plus_assign { // +=
				value = ip.operator(value, .plus, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.dash_assign { // -=
				value = ip.operator(value, .dash, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.star_assign { // *=
				value = ip.operator(value, .star, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.slash_assign { // /=
				value = ip.operator(value, .slash, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.assign { // =
				value = ip.evaluate(expr.right)
			}
			else {
				ip.error('(${@FILE_LINE}) unsupported operator "${expr.operator.kind}" for struct field assign expr',
					pos: expr.pos
				)
				return
			}
		}

		values[field] = value
		env.set_val(ident_val.name, StructVal{
			name:   ident_val.name
			ident:  ident_val.ident
			values: values
		})
		return
	}
	if ident_val is IdentVal {
		mut env := ip.env.find_env_from_ident(ident_val.name) or {
			ip.error('(${@FILE_LINE}) can not assign to undeclared variable "${ident_val.name}"',
				pos: expr.pos
			)
			return
		}
		if meta := env.get_val_meta(ident_val.name) {
			if meta.is_const {
				ip.error('(${@FILE_LINE}) can not assign to const variable "${ident_val.name}"',
					pos: expr.pos
				)
				return
			}
		}

		mut value := Val{}
		match expr.operator.kind {
			.plus_assign { // +=
				value = ip.operator(ident_val.value, .plus, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.dash_assign { // -=
				value = ip.operator(ident_val.value, .dash, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.star_assign { // *=
				value = ip.operator(ident_val.value, .star, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.slash_assign { // /=
				value = ip.operator(ident_val.value, .slash, ip.evaluate(expr.right)) or {
					ip.error('(${@FILE_LINE}) ${err.msg()}')
					return
				}
			}
			.assign { // =
				value = ip.evaluate(expr.right)
			}
			else {
				ip.error('(${@FILE_LINE}) unsupported operator "${expr.operator.kind}" for assign expr',
					pos: expr.pos
				)
				return
			}
		}

		env.set_val(ident_val.name, value.unwrap())
	} else {
		ip.error('(${@FILE_LINE}) can not assign to variable',
			pos: expr.pos
		)
		return
	}
}

pub fn (mut ip Interpreter) assert_stmt(stmt ast.AssertStmt) {
	var := ip.evaluate(stmt.expr)
	if var is BoolVal {
		if !var.value {
			ip.error('(${@FILE_LINE}) assert failed', pos: stmt.pos)
			return
		}
	} else {
		if var is ErrorVal {
			ip.error('(${@FILE_LINE}) ${var.value.text}') // TODO: find out if this produces double output??
			return
		}
		eprintln('(${@FILE_LINE}) TODO this should not happen...')
	}
}

pub fn (mut ip Interpreter) if_stmt(stmt ast.IfStmt) Val {
	var := ip.evaluate(stmt.cond)
	if var is BoolVal {
		if var.value == true {
			return ip.block_stmt(stmt.body as ast.BlockStmt, ip.env) or { return VoidVal{} }
		} else {
			// else if ... { ... }
			for elseif in stmt.elseif {
				elseif_var := ip.evaluate(elseif.cond)
				if elseif_var is BoolVal {
					if elseif_var.value {
						return ip.block_stmt(elseif.body as ast.BlockStmt, ip.env) or {
							return VoidVal{}
						}
					}
				} else {
					match elseif_var {
						ErrorVal, ContinueVal, ReturnVal, BreakVal {
							return elseif_var
						}
						else {
							eprintln('(${@FILE_LINE}) TODO this should not happen...')
							dump(elseif_var)
							return elseif_var
						}
					}
				}
			}
			// else ... { ... }
			if else_stmt := stmt.else {
				return ip.block_stmt(else_stmt as ast.BlockStmt, ip.env) or { return VoidVal{} }
			}
		}
		return var
	}
	return match var {
		ErrorVal, ContinueVal, ReturnVal, BreakVal {
			var
		}
		else {
			eprintln('(${@FILE_LINE}) TODO this should not happen...')
			dump(var)
			var
		}
	}
}

pub fn (mut ip Interpreter) for_stmt(stmt ast.ForStmt) Val {
	if init := stmt.init {
		ip.execute(init)
	}
	for {
		if cond := stmt.cond {
			var := ip.evaluate(cond)
			if var is ErrorVal {
				return var
			}
			if var.eq_v(false) {
				break
			}
		}

		// var := ip.block_stmt(stmt.body as ast.BlockStmt,ip.env) or { VoidVal{} }
		var := ip.execute(stmt.body)
		if var is ErrorVal {
			return var
		}
		if var is BreakVal {
			break
		}

		if incr := stmt.incr {
			ip.evaluate(incr)
		}

		if var is ContinueVal {
			continue
		}
		if var is ReturnVal {
			return var
		}
	}
	return VoidVal{}
}

pub fn (mut ip Interpreter) break_stmt(stmt ast.BreakStmt) Val {
	return BreakVal{}
}

pub fn (mut ip Interpreter) continue_stmt(stmt ast.ContinueStmt) Val {
	return ContinueVal{}
}

pub fn (mut ip Interpreter) return_stmt(stmt ast.ReturnStmt) Val {
	if expr := stmt.expr {
		val := ip.evaluate(expr)
		// dump(val)
		return ReturnVal{
			value: val
		}
	}
	return ReturnVal{
		value: VoidVal{}
	}
}

pub fn (mut ip Interpreter) fn_decl_stmt(stmt ast.FnDeclStmt) {
	ip.fn_expr_transfer_captures(stmt.to_expr() as ast.FnExpr) or {
		ip.error_val('(${@FILE_LINE}) ${err.msg()}', pos: stmt.pos)
	}
	if receiver := stmt.receiver {
		ip.env.set_val(receiver.ident + '.' + stmt.ident, FnVal{
			name:  stmt.ident
			value: stmt
		})
		return
	}
	ip.env.set_val(stmt.ident, FnVal{
		name:  stmt.ident
		value: stmt
	})
}

pub fn (mut ip Interpreter) struct_decl_stmt(stmt ast.StructDeclStmt) {
	// dump(stmt)
	ip.env.set_val(stmt.ident, StructDeclVal{
		name:  stmt.ident
		value: stmt
	})
}

pub fn (mut ip Interpreter) ast_type_struct_init_value(type ast.Type) Val {
	if type is ast.PrimitiveType {
		return match type.type {
			.int {
				IntVal{
					value: 0
				}
			}
			.f64 {
				Float64Val{
					value: 0.0
				}
			}
			.bool {
				BoolVal{
					value: false
				}
			}
			.string {
				StringVal{
					value: ''
				}
			}
			.void {
				VoidVal{}
			}
			.comment, .unknown, .voidptr, .i8, .i16, .i32, .i64, .isize, .u8, .u16, .u32, .u64,
			.usize, .f32, .char, .rune, .array_fixed, .struct, .sum_type, .alias, .enum, .function {
				ip.error_val('(${@FILE_LINE}) could not construct init value of: ${type.type}')
			}
			// none
			// array_dynamic
			// map
			// chan
			// any
			// generic_inst
			// multi_return
			// interface
			// float_literal
			// int_literal
			// aggregate
			// thread
		}
	}

	return ip.error_val('(${@FILE_LINE}) could not construct init value of: ${type}')
}

pub fn (mut ip Interpreter) call_expr(expr ast.CallExpr) Val {
	pos := expr.pos
	// dump(expr)
	val := ip.evaluate(expr.callee).unwrap()
	mut return_val := Val(VoidVal{})
	mut mut_val := val // .value

	// TODO: extract out to own function that supports methods also?
	if mut mut_val is FnVal {
		fn_decl_stmt := mut_val.value
		if expr.args.len != fn_decl_stmt.params.len {
			return ip.error_val('(${@FILE_LINE}) expected ${expr.args.len} args but there was passed ${fn_decl_stmt.params.len} instead',
				pos: pos
			)
		}

		// dump(fn_decl_stmt)

		// Open a new environment, bring in arguments to function's scope and execute the function body
		ip.push_env()

		// TODO: this is a not nice hack to get `f := s.method; f()` working...
		if mut_val.env != unsafe { nil } {
			for k, v in mut_val.env.vals {
				ip.env.vals[k] = v
			}
			unsafe { free(mut_val.env) }
		}

		for i, arg in expr.args {
			param := fn_decl_stmt.params[i]

			// Handle anon function
			if arg is ast.FnExpr {
				fn_expr := arg
				ip.fn_expr_transfer_captures(fn_expr) or {
					ip.error_val('(${@FILE_LINE}) ${err.msg()}', pos: fn_expr.pos)
				}
				ip.env.set_val(param.ident, FnVal{
					name:  param.ident
					value: fn_expr.to_stmt() as ast.FnDeclStmt
				})
				continue
			}

			arg_val := ip.evaluate(arg).unwrap()

			ip.env.set_val(param.ident, arg_val)
		}
		if body := fn_decl_stmt.body {
			return_val = ip.block_stmt(body as ast.BlockStmt, ip.env) or { VoidVal{} }
			// TODO: should be a checker error
			if fn_decl_stmt.return_type.w() != return_val.unwrap().w() {
				return ip.error_val('(${@FILE_LINE}) unexpected return type "${return_val.unwrap().w()}" expected "${fn_decl_stmt.return_type.w()}"',
					pos: pos
				)
			}
		}
		ip.pop_env()
	} else if mut mut_val is StructVal {
		// Open a new environment, bring in the struct receiver name and execute the function body
		ip.push_env()
		member_expr := expr.callee as ast.MemberExpr
		method_name := member_expr.ident
		struct_method_name := mut_val.ident + '.' + method_name

		struct_instance := ip.env.lookup_val(mut_val.name) or {
			return ip.error_val('(${@FILE_LINE}) could not look up struct instance "${mut_val.name}": ${err.msg()}',
				pos: pos
			)
		}

		lookup_val := ip.env.lookup_val(struct_method_name) or {
			return ip.error_val('(${@FILE_LINE}) could not look up method "${struct_method_name}": ${err.msg()}',
				pos: pos
			)
		}
		fn_val := lookup_val as FnVal
		fn_decl_stmt := fn_val.value
		if expr.args.len != fn_decl_stmt.params.len {
			return ip.error_val('(${@FILE_LINE}) expected ${expr.args.len} args but there was passed ${fn_decl_stmt.params.len} instead',
				pos: pos
			)
		}
		if receiver := fn_decl_stmt.receiver {
			ip.env.set_val(receiver.name, struct_instance)
		}

		// dump(fn_val)
		// dump(struct_instance)

		for i, arg in expr.args {
			param := fn_decl_stmt.params[i]

			arg_val := ip.evaluate(arg).unwrap()

			ip.env.set_val(param.ident, arg_val)
		}
		if body := fn_decl_stmt.body {
			return_val = ip.block_stmt(body as ast.BlockStmt, ip.env) or { VoidVal{} }
			// dump(fn_val)
			// TODO: should be a checker error
			if fn_decl_stmt.return_type.w() != return_val.unwrap().w() {
				return ip.error_val('(${@FILE_LINE}) unexpected return "${return_val.unwrap().w()}" expected "${fn_decl_stmt.return_type.w()}"',
					pos: fn_decl_stmt.pos // TODO: add method on FnDeclStmt to extend to some anchor point?: .extend(fn_decl_stmt.body.pos)
				)
			}
		}

		ip.pop_env()
	} else {
		if mut_val is ErrorVal {
			return mut_val
		}
		return ip.error_val('(${@FILE_LINE}) expected type FnVal as value of ident.value, found "${typeof(mut_val).name}" (${mut_val.string()}) instead',
			pos: pos
		)
	}

	return return_val
}

pub fn (mut ip Interpreter) member_expr(expr ast.MemberExpr) Val {
	ident_val := ip.evaluate(expr.left)
	return ident_val.unwrap()
}

pub fn (mut ip Interpreter) group_expr(expr ast.GroupExpr) Val {
	ident_val := ip.evaluate(expr.expr)
	return ident_val.unwrap()
}
