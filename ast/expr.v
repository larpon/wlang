// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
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
	| NilExpr
	| BoolLitExpr // true false
	| FloatLitExpr // 1.1
	| IntegerLitExpr // 1
	| StringExpr // "hello" 'world'
	| StructInitExpr // <Ident>{<...>}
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
	| CompTimeExpr // $<ident> <expr>

// | Comment

pub fn (e Expr) is_literal() bool {
	return match e {
		BoolLitExpr, FloatLitExpr, IntegerLitExpr {
			true
		}
		StringExpr {
			e.hints.has(.compile_time_const)
		}
		else {
			false
		}
	}
}

pub fn (e &Expr) lookup_ident(ident string) ?Expr {
	match e {
		IdentExpr {
			if e.value == ident {
				return e
			}
		}
		ErrorExpr, NilExpr, BoolLitExpr, FloatLitExpr, IntegerLitExpr, StringExpr {}
		InfixExpr {
			if expr := e.left.lookup_ident(ident) {
				return expr
			}
			return e.right.lookup_ident(ident)
		}
		PrefixExpr {
			return e.right.lookup_ident(ident)
		}
		AssignExpr {
			if expr := e.left.lookup_ident(ident) {
				return expr
			}
			return e.right.lookup_ident(ident)
		}
		CallExpr {
			return e.callee.lookup_ident(ident)
		}
		IndexExpr {
			if expr := e.left.lookup_ident(ident) {
				return expr
			}
			return e.index.lookup_ident(ident)
		}
		MemberExpr {
			return e.left.lookup_ident(ident)
		}
		GroupExpr {
			return e.expr.lookup_ident(ident)
		}
		FnExpr {
			if e.ident == ident {
				return e
			}
			for stmt in (e.body as BlockStmt).body {
				if expr := stmt.lookup_ident(ident) {
					return expr
				}
			}
		}
		StructInitExpr {
			for kv_pair in e.fields {
				// if kv_pair.key.contains_ident(ident) {
				// 	exprs_has = true
				// 	break
				// } else
				if expr := kv_pair.value.lookup_ident(ident) {
					return expr
				}
			}
		}
		ArrayInitExpr {
			for expr_ in e.exprs {
				if expr := expr_.lookup_ident(ident) {
					return expr
				}
			}

			if init := e.init {
				if expr := init.lookup_ident(ident) {
					return expr
				}
			}

			if cap := e.cap {
				if expr := cap.lookup_ident(ident) {
					return expr
				}
			}

			return e.len.lookup_ident(ident)
		}
		MapInitExpr {
			for kv_pair in e.kv_exprs {
				if expr := kv_pair.key.lookup_ident(ident) {
					return expr
				} else if expr := kv_pair.value.lookup_ident(ident) {
					return expr
				}
			}

			if init := e.init {
				if expr := init.lookup_ident(ident) {
					return expr
				}
			}

			if cap := e.cap {
				if expr := cap.lookup_ident(ident) {
					return expr
				}
			}

			return e.len.lookup_ident(ident)
		}
		CompTimeExpr {
			return e.expr.lookup_ident(ident)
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
		NilExpr {
			'nil'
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
			'${e.type_ident}{${exprs}}'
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
		CompTimeExpr {
			'($${e.ident} ${e.expr.scope_string()})'
		}
	}
}

pub struct ErrorExpr {
pub mut:
	pos   w.Pos
	value w.WError = w.WError{
		area: .ast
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
	hints Hints = Hints.zero()
}

// <type_ident>{...}
pub struct StructInitExpr {
pub mut:
	pos        w.Pos
	type_ident string
	fields     []KeyValueExpr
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

pub fn (mut sie StructInitExpr) add_field(ident string, scope_id string, expr Expr) {
	assert ident != ''
	assert sie.has_field(ident) == false
	sie.fields << gen_string_key_value_expr(ident, scope_id, expr)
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

pub fn gen_string_key_value_expr(ident string, scope_id string, value Expr) KeyValueExpr {
	return KeyValueExpr{
		key:   IdentExpr{
			value:    ident
			scope_id: scope_id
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

// <value>
pub struct IdentExpr {
pub mut:
	pos      w.Pos
	value    string
	scope_id string
}

pub fn (ie &IdentExpr) scope_id() string {
	return '${ie.scope_id}.${ie.value}'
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

// fn<ident>([<captures>])(<params>) <type> <{<body>}>
pub struct FnExpr {
pub mut:
	pos         w.Pos
	ident       string
	body        Stmt
	scope_id    string
	params      []FnParameter
	captures    []string
	is_method   bool // if `true`, the first `FnParameter` will be the receiver (use `FnExpr.receiver()` method)
	return_type ?types.Type
	foreign_lib ?string // set to the library identifier when declared with `$foreign <lib_ident>`
}

// nil
pub struct NilExpr {
pub mut:
	pos w.Pos
}

pub fn (fe &FnExpr) scope_type_key() string {
	if receiver := fe.receiver() {
		return '${fe.scope_id}.${receiver.type.ident()}'
	}
	return '${fe.scope_id}.${fe.ident}'
}

pub fn (fe &FnExpr) scope_id() string {
	if fe.is_method {
		return '${fe.scope_type_key()}.${fe.ident}'
	}
	return '${fe.scope_id}.${fe.ident}'
}

pub fn (fe &FnExpr) type() types.FnType {
	return types.FnType{
		params:      fe.params.type()
		return_type: fe.return_type
	}
}

pub fn (fe &FnExpr) receiver() ?FnParameter {
	if fe.is_method {
		return fe.params[0]
	}
	return none
}

// pub fn (fe &FnExpr) is_compile_time_compatible() bool {
// 	return fe.captures.len == 0 && !fe.is_method
// }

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
	mut ct := if fe.is_method {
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
	type  types.Type // TODO: is this really needed anymore ??
	// is_mut bool
}

pub fn (fps []FnParameter) type() []types.Parameter {
	mut params := []types.Parameter{}
	for param in fps {
		params << types.Parameter{
			ident: param.ident
			type:  param.type
		}
	}
	return params
}

// <callee>(<args>)
pub struct CallExpr {
pub mut:
	pos      w.Pos
	callee   Expr
	args     []Expr
	scope_id string // the scope id of the call *itself* e.g. `global.main` (if called in script with no main()) or `global.main.main` (if called inside a function called `main`)
}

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
	pos      w.Pos
	left     Expr
	ident    string
	scope_id string
}

pub fn (me MemberExpr) left_most() Expr {
	if me.left is MemberExpr {
		return me.left.left_most()
	}
	return me.left
}

// (<expr)
pub struct GroupExpr {
pub mut:
	pos  w.Pos
	expr Expr
}

// $<ident> <expr>
pub struct CompTimeExpr {
pub mut:
	pos   w.Pos
	ident w.CompileTimeIdent
	expr  Expr
	// scope_id string
}

pub fn expr_literal_string(expr Expr) ?string {
	return match expr {
		IntegerLitExpr {
			expr.value
		}
		FloatLitExpr {
			expr.value
		}
		BoolLitExpr {
			if expr.value {
				'true'
			} else {
				'false'
			}
		}
		StringExpr {
			expr.value
		}
		NilExpr {
			'nil'
		}
		else {
			none
		}
	}
}

pub fn field_default_expr(field types.Field) Expr {
	if lit := field.default_literal {
		return literal_expr_from_type(field.type, lit)
	}
	return type_default_value_expr(field.type)
}

fn literal_expr_from_type(type types.Type, lit string) Expr {
	return match type {
		types.Primitive {
			primitive_type := type.type
			match primitive_type {
				.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .char {
					Expr(IntegerLitExpr{
						value: lit
					})
				}
				.f32, .f64 {
					Expr(FloatLitExpr{
						value: lit
					})
				}
				.bool {
					Expr(BoolLitExpr{
						value: lit == 'true'
					})
				}
				else {
					panic('${@FILE_LINE} TODO for Primitive field type ${type}')
				}
			}
		}
		types.String {
			Expr(StringExpr{
				value: lit
			})
		}
		types.Pointer {
			Expr(NilExpr{})
		}
		else {
			panic('${@FILE_LINE} TODO for field type "${type.type_name()}" ${type.debug()}')
		}
	}
}

pub fn type_default_value_expr(type types.Type) Expr {
	return match type {
		types.Primitive {
			primitive_type := type.type
			match primitive_type {
				.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .char {
					IntegerLitExpr{
						value: '0'
					}
				}
				.f32, .f64 {
					FloatLitExpr{
						value: '0.0'
					}
				}
				.bool {
					BoolLitExpr{
						value: false
					}
				}
				else {
					panic('${@FILE_LINE} TODO for Primitive field type ${type}')
				}
			}
		}
		types.String {
			StringExpr{
				value: ''
			}
		}
		types.Pointer {
			NilExpr{} // TODO: in V this requires `unsafe { nil }` ... not sure we want that in W
		}
		else {
			panic('${@FILE_LINE} TODO for field type "${type.type_name()}" ${type.debug()}')
		}
	}
}
