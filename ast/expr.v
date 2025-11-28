module ast

import w
import w.types
import w.token

// pub const empty_expr = Expr(EmptyExpr(0))
// pub const empty_stmt = Stmt(EmptyStmt(0))
//
// type EmptyExpr = u8
// type EmptyStmt = u8

pub type Expr = ErrorExpr
	| BoolLitExpr // true false
	| FloatLitExpr // 1.1
	| IntegerLitExpr // 1
	| StringExpr // "hello" 'world'
	| StructInitExpr // Ident{ <...>}
	| ArrayInitExpr // [?<<expr>,>]?<type>{<init expr>}
	| MapInitExpr // #[<key expr>]<value expr>{<init expr>} or #{<<key expr>: <value expr>>,}
	| IdentExpr // my_var
	| InfixExpr // <left><operator><right>
	| PrefixExpr // <operator><right>
	| AssignExpr // <left> = <right>
	| CallExpr // <expr>()
	| IndexExpr // <left>[<expr>]
	| MemberExpr // <left>.<ident>
	| GroupExpr // (<expr>)
	| FnExpr // fn<?ident>(<args>) <type> ?<{body}>

// | Comment

// TODO: move to a checker step...
pub fn (e Expr) contains_ident(ident string) bool {
	return match e {
		IdentExpr {
			e.value == ident
		}
		ErrorExpr, BoolLitExpr, FloatLitExpr, IntegerLitExpr, StringExpr {
			false
		}
		InfixExpr {
			e.left.contains_ident(ident) || e.right.contains_ident(ident)
		}
		PrefixExpr {
			e.right.contains_ident(ident)
		}
		AssignExpr {
			e.left.contains_ident(ident) || e.right.contains_ident(ident)
		}
		CallExpr {
			e.callee.contains_ident(ident)
		}
		IndexExpr {
			e.left.contains_ident(ident) || e.index.contains_ident(ident)
		}
		MemberExpr {
			e.left.contains_ident(ident)
		}
		GroupExpr {
			e.expr.contains_ident(ident)
		}
		FnExpr {
			false // TODO: ??
		}
		StructInitExpr {
			mut exprs_has := false
			for kv_pair in e.fields {
				if kv_pair.key.contains_ident(ident) {
					exprs_has = true
					break
				} else if kv_pair.value.contains_ident(ident) {
					exprs_has = true
					break
				}
			}
			for kv_pair in e.methods {
				if kv_pair.key.contains_ident(ident) {
					exprs_has = true
					break
				} else if kv_pair.value.contains_ident(ident) {
					exprs_has = true
					break
				}
			}
			exprs_has
		}
		ArrayInitExpr {
			mut exprs_has := false
			for exprr in e.exprs {
				if exprr.contains_ident(ident) {
					exprs_has = true
					break
				}
			}

			mut init_has := false
			if init := e.init {
				init_has = init.contains_ident(ident)
			}
			mut cap_has := false
			if cap := e.cap {
				cap_has = cap.contains_ident(ident)
			}

			exprs_has || init_has || cap_has || e.len.contains_ident(ident)
		}
		MapInitExpr {
			mut exprs_has := false
			for kv_pair in e.kv_exprs {
				if kv_pair.key.contains_ident(ident) {
					exprs_has = true
					break
				} else if kv_pair.value.contains_ident(ident) {
					exprs_has = true
					break
				}
			}
			mut init_has := false
			if init := e.init {
				init_has = init.contains_ident(ident)
			}
			mut cap_has := false
			if cap := e.cap {
				cap_has = cap.contains_ident(ident)
			}

			exprs_has || init_has || cap_has || e.len.contains_ident(ident)
		}
		// Comment {
		// 	false
		// }
	}
}

// TODO: move to a checker step...
pub fn (e Expr) lookup_ident(ident string) ?Expr {
	match e {
		IdentExpr {
			if Expr(e).contains_ident(ident) {
				return e
			}
		}
		ErrorExpr, BoolLitExpr, FloatLitExpr, IntegerLitExpr, StringExpr {}
		InfixExpr {
			if e.left.contains_ident(ident) {
				return e.left.lookup_ident(ident)
			}
			return e.right.lookup_ident(ident)
		}
		PrefixExpr {
			return e.right.lookup_ident(ident)
		}
		AssignExpr {
			if e.left.contains_ident(ident) {
				return e.left.lookup_ident(ident)
			}
			return e.right.lookup_ident(ident)
		}
		CallExpr {
			return e.callee.lookup_ident(ident)
		}
		IndexExpr {
			if e.left.contains_ident(ident) {
				return e.left.lookup_ident(ident)
			}
			return e.index.lookup_ident(ident)
		}
		MemberExpr {
			return e.left.lookup_ident(ident)
		}
		GroupExpr {
			e.expr.lookup_ident(ident)
		}
		FnExpr {
			// TODO: none
		}
		StructInitExpr {
			// TODO: none
		}
		ArrayInitExpr {
			// TODO: none
		}
		MapInitExpr {
			// TODO: none
		}
		// Comment {
		// 	// none
		// }
	}
	return none
}

pub fn (e Expr) scope_string() string {
	return match e {
		ErrorExpr {
			'(${e.value})'
		}
		BoolLitExpr {
			'${e.value}'
		}
		FloatLitExpr {
			'${e.value}'
		}
		IntegerLitExpr {
			'${e.value}'
		}
		StringExpr {
			'${e.delim + e.value + e.delim}'
		}
		StructInitExpr {
			mut exprs := ''
			for kv_pair in e.fields {
				exprs += '${kv_pair.key.scope_string()}: ${kv_pair.value.scope_string()}, '
			}
			exprs = exprs.trim_right(', ')
			'${e.type}{${exprs}}'
		}
		ArrayInitExpr {
			mut exprs := ''
			for expr in e.exprs {
				exprs += '${expr.scope_string()}, '
			}
			exprs = exprs.trim_right(', ')
			'([${exprs}])'
		}
		MapInitExpr {
			mut exprs := ''
			for kv_pair in e.kv_exprs {
				exprs += '${kv_pair.key.scope_string()}: ${kv_pair.value.scope_string()}, '
			}
			exprs = exprs.trim_right(', ')
			'(#{${exprs}})'
		}
		IdentExpr {
			'${e.value}'
		}
		InfixExpr {
			'(${e.left.scope_string()} ${e.operator.lexeme} ${e.right.scope_string()})'
		}
		PrefixExpr {
			'(${e.operator.lexeme}${e.right.scope_string()})'
		}
		AssignExpr {
			'(${e.left.scope_string()} ${e.operator.lexeme} ${e.right.scope_string()})'
		}
		CallExpr {
			mut args := ''
			for arg in e.args {
				args += '(${arg.scope_string()})'
			}
			'(${e.callee.scope_string()}(${args}))'
		}
		IndexExpr {
			'(${e.left.scope_string()}[${e.index.scope_string()}])'
		}
		MemberExpr {
			'(${e.left.scope_string()}.${e.ident})'
		}
		GroupExpr {
			'(${e.expr.scope_string()})'
		}
		FnExpr {
			// TODO: implement this
			'TODO: scope_string for ${e}'
		}
	}
}

pub struct ErrorExpr {
pub mut:
	pos   w.Pos
	value w.WError = w.WError{
		text: 'undefined expression'
	}
}

pub fn (e ErrorExpr) to_stmt() ErrorStmt {
	return ErrorStmt{
		pos:   e.pos
		value: e.value
	}
}

pub struct BoolLitExpr {
pub mut:
	pos   w.Pos
	value bool
}

pub struct FloatLitExpr {
pub mut:
	pos   w.Pos
	value string
}

pub struct IntegerLitExpr {
pub mut:
	pos   w.Pos
	value string
}

pub struct StringExpr {
pub mut:
	pos   w.Pos
	delim string = "'"
	value string
}

// Ident{...}
pub struct StructInitExpr {
pub mut:
	pos     w.Pos
	type    types.Type
	fields  []KeyValueExpr
	methods []KeyValueExpr
}

pub fn (sie &StructInitExpr) has_field(ident string) bool {
	for field in sie.fields {
		if field.key is IdentExpr {
			if field.key.value == ident {
				return true
			}
		}
	}
	return false
}

pub fn (sie &StructInitExpr) has_method(ident string) bool {
	for method in sie.methods {
		if method.key is IdentExpr {
			if method.key.value == ident {
				return true
			}
		}
	}
	return false
}

pub fn (mut sie StructInitExpr) add_field(ident string, expr Expr) {
	assert ident != ''
	assert sie.has_field(ident) == false
	sie.fields << gen_string_key_value_expr(ident, expr)
}

pub fn (mut sie StructInitExpr) add_method(fn_expr FnExpr) {
	assert fn_expr.ident != ''
	assert sie.has_method(fn_expr.ident) == false
	sie.methods << gen_string_key_value_expr(fn_expr.ident, fn_expr)
}

pub fn (mut sie StructInitExpr) sync_types() {
	mut stype := sie.type as types.Struct
	for i in 0 .. stype.fields.len {
		type_field := stype.fields[i]
		if !sie.has_field(type_field.ident) {
			$if trace_facts ? {
				eprintln('> removing unused field type ${type_field.ident} on struct "${stype.ident}"')
				stype.fields.delete(i)
			}
		}
	}
	for i in 0 .. stype.methods.len {
		type_method := stype.methods[i]
		if !sie.has_method(type_method.ident) {
			$if trace_facts ? {
				eprintln('> removing unused method type ${type_method.ident} on struct "${stype.ident}"')
				stype.methods.delete(i)
			}
		}
	}
	sie.type = stype
}

// [<stuff...>]
pub struct ArrayInitExpr {
pub mut:
	pos   w.Pos
	type  types.Type
	exprs []Expr
	init  ?Expr
	cap   ?Expr
	len   Expr
}

// #[<stuff...>] or #{<stuff...>}
pub struct MapInitExpr {
pub mut:
	pos        w.Pos
	key_type   types.Type
	value_type types.Type
	kv_exprs   []KeyValueExpr
	init       ?Expr
	cap        ?Expr
	len        Expr
}

pub fn gen_string_key_value_expr(ident string, value Expr) KeyValueExpr {
	return KeyValueExpr{
		key:   IdentExpr{
			value: ident
		}
		value: value
	}
}

pub struct KeyValueExpr {
pub mut:
	key   Expr
	value Expr
}

pub fn (kve &KeyValueExpr) key_as_string() string {
	assert kve.key is IdentExpr
	return (kve.key as IdentExpr).value
}

pub struct IdentExpr {
pub mut:
	pos   w.Pos
	value string
	// scope string
}

//
// Complex expressions
//

// 10 + 5 * 2
pub struct InfixExpr {
pub mut:
	pos      w.Pos
	left     Expr
	operator token.Token
	right    Expr
}

// <-/!><expr>
pub struct PrefixExpr {
pub mut:
	pos      w.Pos
	operator token.Token
	right    Expr
}

// `a = b + 5`, `a += c + 2` etc.
pub struct AssignExpr {
pub mut:
	pos      w.Pos
	left     Expr // assigned
	operator token.Token
	right    Expr
}

// fn<ident>?([<captures>])(<params>) ?<type> ?<{<body>}>
pub struct FnExpr {
pub mut:
	pos         w.Pos
	ident       string
	scope       string
	receiver    ?Receiver
	captures    []string
	params      []FnParameter
	body        ?Stmt
	return_type types.Type
}

pub fn (fe FnExpr) scope_type_key() string {
	if receiver := fe.receiver {
		return '${fe.scope}.${receiver.ident}'
	}
	return '${fe.scope}.${fe.ident}'
}

pub fn (fe FnExpr) scope_key() string {
	if _ := fe.receiver {
		return '${fe.scope_type_key()}.${fe.ident}'
	}
	return '${fe.scope}.${fe.ident}'
}

pub fn (fe FnExpr) type() types.FnType {
	mut params := []types.Parameter{}
	for param in fe.params {
		params << types.Parameter{
			ident: param.ident
			type:  param.type
		}
	}
	return types.FnType{
		params:      params
		return_type: fe.return_type
	}
}

@[flag]
pub enum CallType {
	function
	method
	closure
}

pub fn (ct CallType) str() string {
	mut s := if ct.has(.method) {
		'method'
	} else {
		'function'
	}
	if ct.has(.closure) {
		s += '.closure'
	}
	return s
}

pub fn (fe &FnExpr) call_type() CallType {
	mut ct := if _ := fe.receiver {
		CallType.method
	} else {
		CallType.function
	}
	if fe.captures.len > 0 {
		ct.set(.closure)
	}
	return ct
}

pub struct FnParameter {
pub mut:
	pos   w.Pos
	ident string
	type  types.Type
	// is_mut bool
}

pub fn (s &FnExpr) is_anon() bool {
	return s.ident == ''
}

// <callee>(<args>)
pub struct CallExpr {
pub mut:
	pos    w.Pos
	callee Expr
	args   []Expr
	caller string // a scope key e.g. `main.module.main`
}

// pub fn (ce CallExpr) unique_ident() string {
// 	match ce.callee {
// 		IdentExpr {
// 			return (ce.callee as IdentExpr).value
// 		}
// 		MemberExpr {
// 			return 'TODO'
// 			// TODO: get type name transported to CallExpr so we can use it here.
// 			// For this to happen we need the outermost name of the function scope e.g. "main" (TODO),
// 			// the type of the `MemberExpr.left` (TODO), and the `ident`
// 		}
// 		else {}
// 	}
// 	panic('(${@FILE_LINE}) unsupported CallExpr callee: ${ce.callee.type_name()}')
// }

// <left>[<index>]
pub struct IndexExpr {
pub mut:
	pos   w.Pos
	left  Expr
	index Expr
}

// <left>.<ident>
pub struct MemberExpr {
pub mut:
	pos   w.Pos
	left  Expr
	ident string
	scope string
}

// (<expr)
pub struct GroupExpr {
pub mut:
	pos  w.Pos
	expr Expr
}

pub fn (e Expr) used_call_expr() []CallExpr {
	mut call_exprs := []CallExpr{}
	match e {
		ErrorExpr, BoolLitExpr, FloatLitExpr, IntegerLitExpr, StringExpr, IdentExpr {}
		InfixExpr {
			call_exprs << e.left.used_call_expr()
			call_exprs << e.right.used_call_expr()
		}
		PrefixExpr {
			call_exprs << e.right.used_call_expr()
		}
		AssignExpr {
			call_exprs << e.left.used_call_expr()
			call_exprs << e.right.used_call_expr()
		}
		CallExpr {
			call_exprs << e.callee.used_call_expr()
			for arg in e.args {
				call_exprs << arg.used_call_expr()
			}
			call_exprs << e
		}
		IndexExpr {
			call_exprs << e.left.used_call_expr()
			call_exprs << e.index.used_call_expr()
		}
		MemberExpr {
			call_exprs << e.left.used_call_expr()
		}
		GroupExpr {
			call_exprs << e.expr.used_call_expr()
		}
		FnExpr {
			if body := e.body {
				call_exprs << body.used_call_expr()
			}
		}
		StructInitExpr {
			for kv_pair in e.fields {
				// call_exprs << kv_pair.key.used_call_expr()
				call_exprs << kv_pair.value.used_call_expr()
			}
			for kv_pair in e.methods {
				// call_exprs << kv_pair.key.used_call_expr()
				call_exprs << kv_pair.value.used_call_expr()
			}
		}
		ArrayInitExpr {
			for exprr in e.exprs {
				call_exprs << exprr.used_call_expr()
			}
			if init := e.init {
				call_exprs << init.used_call_expr()
			}
			if cap := e.cap {
				call_exprs << cap.used_call_expr()
			}
			call_exprs << e.len.used_call_expr()
		}
		MapInitExpr {
			for kv_pair in e.kv_exprs {
				call_exprs << kv_pair.key.used_call_expr()
				call_exprs << kv_pair.value.used_call_expr()
			}
			if init := e.init {
				call_exprs << init.used_call_expr()
			}
			if cap := e.cap {
				call_exprs << cap.used_call_expr()
			}

			call_exprs << e.len.used_call_expr()
		}
	}
	return call_exprs
}
