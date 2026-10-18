// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

import w
import w.types
import w.token

pub type Expr = ErrorExpr
	| NilExpr
	| BasicLitExpr // 1 (int), 1.1 (float), true/false (bool), 'hello' / "world" (string), c'foo' / c"bar" (C string)
	| StringInterLitExpr // 'a${b}c' interpolated string literal
	| UnionOrStructInitExpr // <Ident>{<...>}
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
	| ContextExpr // context
	| EnumValueExpr // .<ident> (enum field shorthand)
	| CompTimeConstExpr // @<namespace>.<ident>
	| IfExpr // if <expr> { <stmt> } [else if <expr> { <stmt> }]* [else { <stmt> }]
	| CastExpr // <Type>(<expr>) (type cast)
	| MarkExpr // See `MarkKind`, e.g. `.deleted`
	| ChanExpr // `chan T{}`, `<-ch`, `ch <- x`, `select { ... }` (`.fmt` parser mode only)

// | Comment

// is_none returns `true` when `e` is a `none` literal.
pub fn (e &Expr) is_none() bool {
	return e is NilExpr && e.is_none
}

// is_error_call returns `true` when `e` is a call to the builtin `error(...)`.
pub fn (e &Expr) is_error_call(a &AST) bool {
	if e is CallExpr {
		callee := a.expr(e.callee)
		return callee is IdentExpr && callee.value == w.c_builtin_error_ident
	}
	return false
}

// is_no_return_call returns `true` when `e` is a call to `panic(...)` or `exit(...)`.
pub fn (e &Expr) is_no_return_call(a &AST) bool {
	if e is CallExpr {
		callee := a.expr(e.callee)
		return callee is IdentExpr && callee.value in ['panic', 'exit']!
	}
	return false
}

// `if <expr> { <stmt> }`
// `match <expr> { <case_val> { <stmt> } ... [else { <stmt> }] }`
// When is_expr == true, used as expression: `x :: if <expr> { <expr> } else { <expr> }`
pub struct IfExpr {
pub mut:
	pos          w.Pos
	is_expr      bool   // true when used as expression (requires else)
	match_expr   ExprId // original match subject or `c_nothing` for regular if
	cond         ExprId
	body         StmtId
	elseif       []ElseIf
	else         StmtId // 0 = no else
	unwrap_ident string // `x` in `if x := f() {`, empty if `none`
}

pub fn (s IfExpr) is_match() bool {
	return s.match_expr != c_nothing
}

pub struct ElseIf {
pub mut:
	pos     w.Pos
	prelude []StmtId // for stmts that should be injected before `cond` (useful for "temp" variables)
	cond    ExprId
	body    StmtId
}

pub fn (e Expr) is_literal() bool {
	return match e {
		BasicLitExpr {
			match e.kind {
				.integer, .float, .bool, .rune { true }
				.string, .cstring { e.hints.has(.compile_time_const) }
			}
		}
		else {
			false
		}
	}
}

// is_untyped_int_literal returns `true` if `id` is an *untyped* integer literal.
pub fn (a &AST) is_untyped_int_literal(id ExprId) bool {
	if id == c_nothing {
		return false
	}
	expr := a.expr(id)
	if expr is PrefixExpr {
		if expr.operator.kind != .dash {
			return false
		}
		right := a.expr(expr.right)
		if right is BasicLitExpr {
			return right.kind == .integer && right.type == .unknown
		}
		return false
	}
	if expr is BasicLitExpr {
		return expr.kind == .integer && expr.type == .unknown
	}
	return false
}

// can_be_used_at_compile_time returns `true` if `e` can (should be able to) be reduced to a constant value at compile time.
pub fn (a &AST) can_be_used_at_compile_time(e Expr) bool {
	match e {
		BasicLitExpr {
			return match e.kind {
				.integer, .float, .bool, .rune { true }
				.string, .cstring { e.hints.has(.compile_time_const) }
			}
		}
		CompTimeExpr {
			return true
		}
		GroupExpr {
			return a.can_be_used_at_compile_time(a.expr(e.expr))
		}
		CastExpr {
			return a.can_be_used_at_compile_time(a.expr(e.expr))
		}
		PrefixExpr {
			return a.can_be_used_at_compile_time(a.expr(e.right))
		}
		InfixExpr {
			return a.can_be_used_at_compile_time(a.expr(e.left))
				&& a.can_be_used_at_compile_time(a.expr(e.right))
		}
		else {}
	}
	return false
}

@[params]
pub struct LookupIdentConfig {
pub:
	ignore_decls bool // ignore `DeclStmt`/`FnExpr` "name" `ident`s (`x` in `x :: fn() {}`)
}

pub fn (e &Expr) lookup_ident(a &AST, ident string, cfg LookupIdentConfig) ?Expr {
	match e {
		IdentExpr {
			if e.value == ident {
				return e
			}
		}
		ErrorExpr, NilExpr, BasicLitExpr, ContextExpr, EnumValueExpr, CompTimeConstExpr {}
		StringInterLitExpr {
			for expr_id in e.expr_ids {
				if expr := a.expr(expr_id).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
			if e.at_expr != c_nothing {
				if expr := a.expr(e.at_expr).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
		}
		InfixExpr {
			if expr := a.expr(e.left).lookup_ident(a, ident, cfg) {
				return expr
			}
			return a.expr(e.right).lookup_ident(a, ident, cfg)
		}
		PrefixExpr {
			return a.expr(e.right).lookup_ident(a, ident, cfg)
		}
		AssignExpr {
			if expr := a.expr(e.left).lookup_ident(a, ident, cfg) {
				return expr
			}
			return a.expr(e.right).lookup_ident(a, ident, cfg)
		}
		CallExpr {
			if expr := a.expr(e.callee).lookup_ident(a, ident, cfg) {
				return expr
			}
			for arg in e.args {
				if expr := a.expr(arg).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
			if e.or_block != c_nothing {
				return a.stmt(e.or_block).lookup_ident(a, ident, cfg)
			}
		}
		IndexExpr {
			if expr := a.expr(e.left).lookup_ident(a, ident, cfg) {
				return expr
			}
			if expr := a.expr(e.index).lookup_ident(a, ident, cfg) {
				return expr
			}
			if e.or_block != c_nothing {
				return a.stmt(e.or_block).lookup_ident(a, ident, cfg)
			}
		}
		MemberExpr {
			return a.expr(e.left).lookup_ident(a, ident, cfg)
		}
		GroupExpr {
			return a.expr(e.expr).lookup_ident(a, ident, cfg)
		}
		FnExpr {
			if !cfg.ignore_decls && e.ident == ident {
				return e
			}
			body := a.stmt(e.body)
			if body is BlockStmt {
				for stmt_id in body.body {
					if expr := a.stmt(stmt_id).lookup_ident(a, ident, cfg) {
						return expr
					}
				}
			}
		}
		UnionOrStructInitExpr {
			for kv_pair in e.fields {
				if expr := a.expr(kv_pair.value).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
		}
		ArrayInitExpr {
			for expr_id in e.exprs {
				if expr := a.expr(expr_id).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
			if e.init != c_nothing {
				if expr := a.expr(e.init).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
			if e.cap != c_nothing {
				if expr := a.expr(e.cap).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
			if e.allocator != c_nothing {
				if expr := a.expr(e.allocator).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
			if e.len != c_nothing {
				return a.expr(e.len).lookup_ident(a, ident, cfg)
			}
		}
		MapInitExpr {
			for kv_pair in e.kv_exprs {
				if expr := a.expr(kv_pair.key).lookup_ident(a, ident, cfg) {
					return expr
				} else if expr := a.expr(kv_pair.value).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
			if e.allocator != c_nothing {
				return a.expr(e.allocator).lookup_ident(a, ident, cfg)
			}
		}
		CompTimeExpr {
			return a.expr(e.expr).lookup_ident(a, ident, cfg)
		}
		CastExpr {
			return a.expr(e.expr).lookup_ident(a, ident, cfg)
		}
		IfExpr {
			if res := a.expr(e.cond).lookup_ident(a, ident, cfg) {
				return res
			}
			if res := a.stmt(e.body).lookup_ident(a, ident, cfg) {
				return res
			}
			for elif in e.elseif {
				if res := a.expr(elif.cond).lookup_ident(a, ident, cfg) {
					return res
				}
				if res := a.stmt(elif.body).lookup_ident(a, ident, cfg) {
					return res
				}
			}
			if e.else != c_nothing {
				return a.stmt(e.else).lookup_ident(a, ident, cfg)
			}
		}
		MarkExpr, ChanExpr {}
	}
	return none
}

pub fn (e Expr) scope_string(a &AST) string {
	return match e {
		ErrorExpr {
			'(${e.value})'
		}
		NilExpr {
			'nil'
		}
		BasicLitExpr {
			match e.kind {
				.integer, .float, .bool {
					'${e.value}'
				}
				.string {
					'${e.delim + e.value + e.delim}'
				}
				.cstring {
					'c${e.delim + e.value + e.delim}'
				}
				.rune {
					'`${e.value}`'
				}
			}
		}
		StringInterLitExpr {
			mut s := e.delim + e.values[0] or { '' }
			for i, expr_id in e.expr_ids {
				s += '$' + '{${a.expr(expr_id).scope_string(a)}}' + (e.values[i + 1] or { '' })
			}
			s + e.delim
		}
		UnionOrStructInitExpr {
			mut exprs := ''
			for kv_pair in e.fields {
				exprs += '${a.expr(kv_pair.key).scope_string(a)}: ${a.expr(kv_pair.value).scope_string(a)}, '
			}
			exprs = exprs.trim_right(', ')
			'${e.type_ident}{${exprs}}'
		}
		ArrayInitExpr {
			mut exprs := ''
			for expr_id in e.exprs {
				exprs += '${a.expr(expr_id).scope_string(a)}, '
			}
			exprs = exprs.trim_right(', ')
			'([${exprs}])'
		}
		MapInitExpr {
			mut exprs := ''
			for kv_pair in e.kv_exprs {
				exprs += '${a.expr(kv_pair.key).scope_string(a)}: ${a.expr(kv_pair.value).scope_string(a)}, '
			}
			exprs = exprs.trim_right(', ')
			'(#{${exprs}})'
		}
		IdentExpr {
			'${e.value}'
		}
		InfixExpr {
			'(${a.expr(e.left).scope_string(a)} ${e.operator.lexeme} ${a.expr(e.right).scope_string(a)})'
		}
		PrefixExpr {
			'(${e.operator.lexeme}${a.expr(e.right).scope_string(a)})'
		}
		AssignExpr {
			'(${a.expr(e.left).scope_string(a)} ${e.operator.lexeme} ${a.expr(e.right).scope_string(a)})'
		}
		CallExpr {
			mut args := ''
			for arg_id in e.args {
				args += '(${a.expr(arg_id).scope_string(a)})'
			}
			'(${a.expr(e.callee).scope_string(a)}(${args}))'
		}
		IndexExpr {
			'(${a.expr(e.left).scope_string(a)}[${a.expr(e.index).scope_string(a)}])'
		}
		MemberExpr {
			'(${a.expr(e.left).scope_string(a)}.${e.ident})'
		}
		GroupExpr {
			'(${a.expr(e.expr).scope_string(a)})'
		}
		FnExpr {
			mut head := 'fn'
			mut params := []string{}
			for i, param in e.params {
				if e.is_method && i == 0 {
					head += ' (${param.ident} ${param.type.ident()})'
					continue
				}
				type_ident := if param.is_variadic {
					'...${param.type.ident().trim_string_left('[]')}'
				} else {
					param.type.ident()
				}
				params << '${param.ident} ${type_ident}'
			}
			if e.captures.len > 0 {
				head += ' [${e.captures.join(', ')}]'
			}
			name := if e.is_anonymous { ' ' } else { ' ${e.ident}' }
			ret := if rt := e.return_type.get() { ' ${rt.ident()}' } else { '' }
			'${head}${name}(${params.join(', ')})${ret} { ${a.stmt(e.body).scope_string(a)} }'
		}
		CompTimeExpr {
			'($${e.ident} ${a.expr(e.expr).scope_string(a)})'
		}
		ContextExpr {
			'context'
		}
		EnumValueExpr {
			'.${e.ident}'
		}
		CompTimeConstExpr {
			'@${e.namespace}.${e.ident}'
		}
		CastExpr {
			'${e.type.ident()}(${a.expr(e.expr).scope_string(a)})'
		}
		IfExpr {
			if e.is_match() {
				mut cases := '${a.expr(e.cond).scope_string(a)} { ${a.stmt(e.body).scope_string(a)} } '
				for elif in e.elseif {
					cases += '${a.expr(elif.cond).scope_string(a)} { ${a.stmt(elif.body).scope_string(a)} } '
				}
				mut els := ''
				if e.else != c_nothing {
					els = 'else { ${a.stmt(e.else).scope_string(a)} }'
				}
				'match (${a.expr(e.match_expr).scope_string(a)}) { ${cases}${els}}'
			} else {
				mut elifs := ''
				for elif in e.elseif {
					elifs += 'else if (${a.expr(elif.cond).scope_string(a)}) { ${a.stmt(elif.body).scope_string(a)} } '
				}
				mut els := ''
				if e.else != c_nothing {
					els = 'else { ${a.stmt(e.else).scope_string(a)} }'
				}
				'if (${a.expr(e.cond).scope_string(a)}) { ${a.stmt(e.body).scope_string(a)} } ${elifs}${els}'
			}
		}
		MarkExpr {
			'<${e.kind}>'
		}
		ChanExpr {
			'<chan ${e.kind}>'
		}
	}
}

// BUG: workaround for V bug when accessing a sumtype var with a field common to all variants in `if v != Sumtype {}` scopes.
pub fn (e &Expr) pos_bug() w.Pos {
	return match e {
		ErrorExpr {
			e.pos
		}
		NilExpr {
			e.pos
		}
		BasicLitExpr {
			e.pos
		}
		StringInterLitExpr {
			e.pos
		}
		UnionOrStructInitExpr {
			e.pos
		}
		ArrayInitExpr {
			e.pos
		}
		MapInitExpr {
			e.pos
		}
		IdentExpr {
			e.pos
		}
		InfixExpr {
			e.pos
		}
		PrefixExpr {
			e.pos
		}
		AssignExpr {
			e.pos
		}
		CallExpr {
			e.pos
		}
		IndexExpr {
			e.pos
		}
		MemberExpr {
			e.pos
		}
		GroupExpr {
			e.pos
		}
		FnExpr {
			e.pos
		}
		CompTimeExpr {
			e.pos
		}
		ContextExpr {
			e.pos
		}
		EnumValueExpr {
			e.pos
		}
		CompTimeConstExpr {
			e.pos
		}
		CastExpr {
			e.pos
		}
		IfExpr {
			e.pos
		}
		MarkExpr {
			e.pos
		}
		ChanExpr {
			e.pos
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

pub enum BasicLitKind as u8 {
	integer // 1, 0xff, 0b1010, 0o755, 1_000
	float   // 1.0, 1e10
	string  // 'hello' / "world"
	cstring // c'foo' (null-terminated &char pointer)
	bool    // true / false
	rune    // `a`, `🌍`, `\n`
}

// ('/")<literal>('/")
pub struct BasicLitExpr {
pub mut:
	pos   w.Pos
	kind  BasicLitKind
	value string
	type  w.Type // NOTE: the final, CAT resolved, type
	// fields for strings and C strings
	raw    string // 1:1 with source (between delimiters)
	delim  string = "'"
	is_raw bool // `r'...'`
	hints  w.Hints = w.Hints.zero()
}

// 'pre${exprs[0]}mid${exprs[1]}post' string interpolation literal.
pub struct StringInterLitExpr {
pub mut:
	pos         w.Pos
	delim       string = "'"
	scope_id    string
	values      []string
	raws        []string // 1:1 as source
	expr_ids    []ExprId
	fmts        []string
	at_expr     ExprId // `@(<expr>)` postfix for passing an explicit allocator for the interpolation intermediates
	is_comptime bool   // `@comptime` postfix in `'${constant}'@comptime`
	is_temp     bool   // `@temp` (for `.fmt` mode). NOTE: `@temp` parses to `@(context.temp_allocator)` and is in `at_expr`
	is_error    bool   // `@error` (for `.fmt` mode). NOTE: `@error` parses to `@(context.error_allocator)` and is in `at_expr`
}

// <type_ident>{...}
pub struct UnionOrStructInitExpr {
pub mut:
	pos             w.Pos
	type_ident      string
	is_union        bool
	fields          []KeyValueExpr
	origin_scope_id string       // NOTE: only has value != '' when it is from a module e.g.: `mod.<type_ident>{...}`
	poly_args       []types.Type // `.<T, ...>` arguments
}

// at_allocator_field returns the `@allocator:` init field if present, `none otherwise.
pub fn (sie &UnionOrStructInitExpr) at_allocator_field(a &AST) ?KeyValueExpr {
	for kv in sie.fields {
		key := a.expr(kv.key)
		if key is IdentExpr {
			if key.value == w.c_at_allocator_key {
				return kv
			}
		}
	}
	return none
}

// spread_field returns a `...<expr>` init field if present, `none otherwise.
pub fn (sie &UnionOrStructInitExpr) spread_field(a &AST) ?KeyValueExpr {
	for kv in sie.fields {
		key := a.expr(kv.key)
		if key is IdentExpr {
			if key.value == w.c_spread_init_key {
				return kv
			}
		}
	}
	return none
}

// delete_spread_field deletes the first `...<expr>` init field found.
pub fn (mut sie UnionOrStructInitExpr) delete_spread_field(mut a AST) {
	for i, kv in sie.fields {
		key := a.expr(kv.key)
		if key is IdentExpr {
			if key.value == w.c_spread_init_key {
				a.delete_expr(kv.key)
				sie.fields.delete(i)
				return
			}
		}
	}
}

pub fn (sie &UnionOrStructInitExpr) has_field(a &AST, ident string) bool {
	for field in sie.fields {
		key := a.expr(field.key)
		if key is IdentExpr {
			if key.value == ident {
				return true
			}
		}
	}
	return false
}

pub fn (mut sie UnionOrStructInitExpr) add_field(mut a AST, ident string, scope_id string, expr ExprId) {
	assert ident != ''
	assert sie.has_field(a, ident) == false
	sie.fields << gen_string_key_value_expr(mut a, ident, scope_id, expr)
}

// []<Type>{...}
// [<length expr>]<Type>{...} (<expr> for fixed-size arrays)
pub struct ArrayInitExpr {
pub mut:
	pos       w.Pos
	type      types.Type
	exprs     []ExprId
	init      ExprId // 0 = none
	cap       ExprId // 0 = none
	len       ExprId
	allocator ExprId // 0 = none, the `@allocator:` field for `[]<Type>{...}`
	is_fixed  bool   // `true` for `[<length expr>]<Type>{...}`, `false` for `[]<Type>{...}` or short `[1, 2]`
}

// #[<stuff...>] or #{<stuff...>}
pub struct MapInitExpr {
pub mut:
	pos        w.Pos
	key_type   types.Type
	value_type types.Type
	kv_exprs   []KeyValueExpr
	allocator  ExprId
}

pub fn gen_string_key_value_expr(mut a AST, ident string, scope_id string, value ExprId) KeyValueExpr {
	return KeyValueExpr{
		key:   a.make_expr(IdentExpr{
			value:    ident
			scope_id: scope_id
		})
		value: value
	}
}

pub struct KeyValueExpr {
pub mut:
	key   ExprId
	value ExprId
}

pub fn (kve &KeyValueExpr) key_as_string(a &AST) string {
	key := a.expr(kve.key)
	assert key is IdentExpr
	return (key as IdentExpr).value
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

// 10 + 5 * 2 (`<expr> + <expr> * <expr>`)
pub struct InfixExpr {
pub mut:
	pos      w.Pos
	left     ExprId
	operator token.Token
	right    ExprId
}

// <-/!><expr>
pub struct PrefixExpr {
pub mut:
	pos      w.Pos
	operator token.Token
	right    ExprId
}

// `a = b + 5`, `a += c + 2` etc.
pub struct AssignExpr {
pub mut:
	pos      w.Pos
	left     ExprId // assigned
	operator token.Token
	right    ExprId
	src_op   token.Token // `fmt` helper to know if this came from `x++`, `x--` etc.
}

// Foreign represents data from `$foreign <lib> [<symbol>]`.
pub struct Foreign {
pub:
	lib       string // the `<lib>` from `$foreign <lib>`
	symbol    string // the `<symbol>` from `$foreign <lib> [<symbol>]`. empty when the W identifier is used as the symbol
	is_getter bool   // `true` if declared as `$foreign <lib> fn '<getter>'` // TODO: a keeper? Nice for certain C interop (like errno) :/
}

// Instead of `?Foreign` field
pub struct OptForeign {
pub:
	present bool
	value   Foreign
}

// opt_foreign returns ("converts") `f` to `OptForeign`.
pub fn opt_foreign(f ?Foreign) OptForeign {
	if value := f {
		return OptForeign{
			present: true
			value:   value
		}
	}
	return OptForeign{}
}

// get returns `Foreign`, or `none`.
pub fn (o OptForeign) get() ?Foreign {
	if o.present {
		return o.value
	}
	return none
}

// fn<ident>([<captures>])(<params>) <type> <{<body>}>
pub struct FnExpr {
pub mut:
	pos          w.Pos
	ident        string
	body         StmtId
	scope_id     string
	params       []FnParameter
	captures     []string
	is_method    bool // if `true`, the first `FnParameter` will be the receiver (use `FnExpr.receiver()` method)
	is_anonymous bool // `true` for `fn() ... { ... }`)
	is_pub       bool // `true` if declared `pub`
	return_type  types.OptType
	foreign      OptForeign
	attributes   [4]Attribute
	modify_body  StmtId = c_nothing // `$modify { ... }` block between signature and body (polymorphic fns only)
	poly_params  []PolyParamDecl // `fn f.<$T>()`
}

// is_polymorphic returns `true` if the fn declares `.<$T>` or any parameter or return type is a `$T` type parameter.
pub fn (fe &FnExpr) is_polymorphic() bool {
	if fe.poly_params.len > 0 {
		return true
	}
	for param in fe.params {
		if param.type.has_poly_param() {
			return true
		}
	}
	if rt := fe.return_type.get() {
		return rt.has_poly_param()
	}
	return false
}

// signature_has_unresolved_fixed_array returns `true` if any parameter or return type is a `[<length expr>]T`.
pub fn (fe &FnExpr) signature_has_unresolved_fixed_array() bool {
	for param in fe.params {
		if param.type.has_deferred(fixed_array_only: true) {
			return true
		}
	}
	if rt := fe.return_type.get() {
		return rt.has_deferred(fixed_array_only: true)
	}
	return false
}

// `nil` / `none`
pub struct NilExpr {
pub mut:
	pos     w.Pos
	is_none bool // `true` == this a `none` literal
}

pub fn (fe &FnExpr) scope_type_key() string {
	if receiver := fe.receiver() {
		return '${fe.scope_id}.${receiver.type.method_receiver_ident()}'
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
	pos         w.Pos
	ident       string
	type        types.Type
	is_variadic bool // `true` for `ident ...Type` (var arg)
}

pub fn (fps []FnParameter) type() []types.Parameter {
	mut params := []types.Parameter{}
	for param in fps {
		params << types.Parameter{
			ident:       param.ident
			type:        param.type
			is_variadic: param.is_variadic
		}
	}
	return params
}

// <callee>(<args>)
pub struct CallExpr {
pub mut:
	pos                  w.Pos
	callee               ExprId
	args                 []ExprId
	scope_id             string // the scope id of the call *itself* e.g. `global.main` (if called in script with no main()) or `global.main.main` (if called inside a function called `main`)
	or_block             StmtId = c_nothing // `or { ... }`
	propagate            bool          // `f()!` / `f()?` bubble error/none up
	is_receiver_injected bool          // `true` if method receiver is in `args[0]` (set by the CAT)
	poly_args            []types.Type  // `.<T, ...>` arguments
	is_spawn             bool          // `true` if `spawn <call>` is used
	thread_type          types.OptType // (`async`) `thread` type that the `spawn`ed call return
}

// end_pos returns the pos of the last argument if any, otherwise the call's own pos.
pub fn (c &CallExpr) end_pos(a &AST) w.Pos {
	if c.args.len > 0 {
		return a.expr(c.args.last()).pos_bug()
	}
	return c.pos
}

// <left>[<index>] [or { <block> }]
pub struct IndexExpr {
pub mut:
	pos      w.Pos
	left     ExprId
	index    ExprId
	or_block StmtId // 0 = no `or { }` block
}

// <left>.<ident>
pub struct MemberExpr {
pub mut:
	pos       w.Pos
	left      ExprId
	ident     string
	dyn_ident ExprId // 0 = none, the `<expr>` of comptime dynamic member access `x.$(<expr>)`
	scope_id  string
}

// left_most returns the expression "to the left most of" `id`.
// left_most is used for walking e.g. MemberExpr (`<ident>.field.field.method()`) backwards.
pub fn (a &AST) left_most(id ExprId) Expr {
	e := a.expr(id)
	if e is GroupExpr {
		return a.left_most(e.expr)
	}
	if e is MemberExpr {
		return a.left_most(e.left)
	}
	return e
}

// member_ident_path returns the dotted path of an `a.b.c` chain of idents.
// member_ident_path returns `none` for invalid chains or chains that has mixed in calls() etc.
pub fn (a &AST) member_ident_path(id ExprId) ?string {
	e := a.expr(id)
	if e is IdentExpr {
		return e.value
	}
	if e is MemberExpr {
		return '${a.member_ident_path(e.left)?}.${e.ident}'
	}
	if e is IndexExpr {
		if e.or_block != c_nothing {
			return none
		}
		index := a.expr(e.index)
		index_key := if index is IdentExpr {
			index.value
		} else if index is BasicLitExpr && (index as BasicLitExpr).kind == .integer {
			(index as BasicLitExpr).value
		} else {
			return none
		}
		return '${a.member_ident_path(e.left)?}[${index_key}]'
	}
	return none
}

// (<expr)
pub struct GroupExpr {
pub mut:
	pos  w.Pos
	expr ExprId
}

// $<ident> <expr>
pub struct CompTimeExpr {
pub mut:
	pos       w.Pos
	ident     w.CompileTimeIdent
	expr      ExprId
	poly_args []types.Type // `.<T>` argument of `$to.<T>(<ptr>)` (only needed for fmt?)
	// scope_id string
}

// context
pub struct ContextExpr {
pub:
	pos w.Pos
}

// .<ident> (enum field shorthand, e.g. `.circle`)
// NOTE: This expression type is replaced/rewritten to MemberExpr in the CAT when the type has been resolved.
// So this node should never be present in a fully resolved AST.
pub struct EnumValueExpr {
pub mut:
	pos      w.Pos
	ident    string // "circle" (without the leading dot)
	scope_id string
}

// <Type>(<expr>) type cast (`i16(x)`, `u32(42)`, &void(s), &Struct(s)).
pub struct CastExpr {
pub mut:
	pos          w.Pos
	type         types.Type
	expr         ExprId
	is_generated bool // `true` for CAT generated casts TODO: should not be necessary to exempt from cast checks :(
}

// @<namespace>.<ident> (e.g., @os.linux, @arch.amd64, @code.line)
pub struct CompTimeConstExpr {
pub:
	pos       w.Pos
	namespace string // "os", "arch", "code"
	ident     string // "linux", "amd64", "line"
}

pub fn expr_literal_string(expr Expr) ?string {
	return match expr {
		BasicLitExpr {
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

pub fn field_default_expr(mut a AST, field types.Field, origin_scope_id string) ExprId {
	assert origin_scope_id != ''
	if field.default_expr != 0 {
		return ExprId(field.default_expr)
	}
	return type_default_value_expr(mut a, field.type, origin_scope_id)
}

pub fn type_default_value_expr(mut a AST, type types.Type, origin_scope_id string) ExprId {
	assert origin_scope_id != ''
	if type.is_ref() {
		return a.make_expr(NilExpr{}) // TODO: in V this requires `unsafe { nil }` ... not sure we want that in W
	}
	return match type {
		types.Primitive {
			primitive_type := type.type
			match primitive_type {
				.i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .char {
					a.make_expr(BasicLitExpr{
						kind:  .integer
						value: '0'
					})
				}
				.f32, .f64 {
					a.make_expr(BasicLitExpr{
						kind:  .float
						value: '0.0'
					})
				}
				.bool {
					a.make_expr(BasicLitExpr{
						kind:  .bool
						value: 'false'
					})
				}
				else {
					panic('${@FILE_LINE} TODO for Primitive field type ${type}')
				}
			}
		}
		types.String {
			a.make_expr(BasicLitExpr{
				kind:  .string
				value: ''
			})
		}
		types.Rune {
			a.make_expr(BasicLitExpr{
				kind:  .rune
				value: ''
			})
		}
		types.FnType {
			a.make_expr(NilExpr{})
		}
		types.Alias {
			type_default_value_expr(mut a, type.target_type, origin_scope_id)
		}
		types.FixedArray {
			if type.len < 0 {
				// NOTE: quirk: a fixed array inferred during comptime may not yet have resolved (`len < 0`, `cap: -1`) currently panics
				// So we return an empty fixed size array init. `resolve_fixed_array_sizes` *should* correct the sizes once they are known
				a.make_expr(ArrayInitExpr{
					type:     type
					is_fixed: true
				})
			} else {
				mut elems := []ExprId{cap: type.len}
				for _ in 0 .. type.len {
					elems << type_default_value_expr(mut a, type.value_type, origin_scope_id)
				}
				a.make_expr(ArrayInitExpr{
					type:     type
					is_fixed: true
					exprs:    elems
					len:      a.make_expr(BasicLitExpr{
						kind:  .integer
						value: '${type.len}'
					})
				})
			}
		}
		types.Array {
			// NOTE: `len` is left unset (`c_nothing`) CAT should desugar as an empty `[]<Type>{}`. `type` is the array element/value type
			a.make_expr(ArrayInitExpr{
				type:     type.value_type
				is_fixed: false
			})
		}
		types.Map {
			// NOTE: empty map `#[K]V{}`. CAT should desugar it to `__new_map(...)`
			a.make_expr(MapInitExpr{
				key_type:   type.key_type
				value_type: type.value_type
			})
		}
		types.Struct, types.Union {
			// NOTE: CAT's `fill_union_or_struct_init_defaults` should handle the empty body.
			a.make_expr(UnionOrStructInitExpr{
				type_ident:      type.ident
				is_union:        type is types.Union
				origin_scope_id: origin_scope_id
			})
		}
		types.Deferred {
			panic('${@FILE_LINE} Field type "Deferred" is not resolved yet, so it can not get a default value. ${type.debug()}')
		}
		types.TRef {
			panic('${@FILE_LINE} Field type "TRef" must be resolved (e.g. via `Facts.resolve_type(t, key, alias: true)`) before reaching here. ${type.debug()}')
		}
		else {
			panic('${@FILE_LINE} TODO for field type "${type.type_name()}" ${type.debug()}')
		}
	}
}

pub enum ChanExprKind {
	init   // `chan T{cap: n}`
	pop    // `<-ch`
	push   // `ch <- x`
	select // `select { ... }`
}

pub enum SelectBranchKind {
	pop_decl   // `x := <-ch {`
	pop_assign // `x = <-ch {`
	push       // `ch <- x {`
	timeout    // `<expr> {`
	else       // `else {`
}

// `select` branch
pub struct SelectBranch {
pub mut:
	pos   w.Pos
	kind  SelectBranchKind
	ident string // `x` of `x := <-ch {`
	left  ExprId // `x` of `x = <-ch {`
	expr  ExprId // `.pop`/`.push` `ChanExpr` or timeout expression
	body  StmtId
}

pub struct ChanExpr {
pub mut:
	pos       w.Pos
	kind      ChanExprKind
	elem_type types.Type = types.c_type_unknown // `.init`
	cap       ExprId // `.init`, 0 = none
	left      ExprId // `.push` channel
	right     ExprId // `.pop` channel, `.push` value
	or_block  StmtId = c_nothing
	propagate bool
	branches  []SelectBranch // `.select`
}
