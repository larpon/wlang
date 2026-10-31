// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import w
$import w.token
$import w.types

pub enum ExprKind {
	error_expr
	nil_lit
	basic_lit // 1 (int), 1.1 (float), true/false (bool), 'hello' / "world" (string), c'foo' / c"bar" (C string)
	string_inter // 'a${b}c' interpolated string literal
	struct_init // <Ident>{<...>}
	array_init // [?<<expr>,>]?<type>{<init expr>}
	map_init // #[<key expr>]<value expr>{<init expr>} or #{<<key expr>: <value expr>>,}
	ident // my_var
	infix // <left><operator><right>
	prefix // <operator><right>
	assign // <left> = <right>
	call // <expr>()
	index // <left>[<expr>]
	member // <left>.<ident>
	group // (<expr>)
	fn_expr // fn<?ident>(<args>) <type> ?<{body}>
	comptime_expr // $<ident> <expr>
	context_expr // context
	enum_value // .<ident> (enum field shorthand)
	comptime_const // @<namespace>.<ident>
	if_expr // if <expr> { <stmt> } [else if <expr> { <stmt> }]* [else { <stmt> }]
	cast_expr // <Type>(<expr>) (type cast)
	mark // See `MarkKind`, e.g. `.deleted`
	chan_expr // `chan T{}`, `<-ch`, `ch <- x`, `select { ... }` (`.fmt` parser mode only)
}

// ExprData is the tagged-union data of an `Expr`; `Expr.kind` selects the live member.
pub union ExprData {
	lit        BasicLitData // basic_lit
	sinter     SinterDataId // string_inter, `Ast.sinter_data`
	struct_ini StructInitData // struct_init
	array_ini  ArrayInitData // array_init
	map_ini    MapInitData // map_init
	ident      IdentData // ident, enum_value, member
	infix      InfixData // infix, assign
	prefix     PrefixData // prefix
	call       CallData // call
	index      IndexData // index
	group      GroupData // group, cast_expr
	fn         FnDataId // fn_expr, `Ast.fn_data`
	ct         ComptimeExprData // comptime_expr
	ct_const   ComptimeConstData // comptime_const
	if         IfExprData // if_expr
	mark       MarkData // mark
	err        ErrorData // error_expr
	chan       ChanData // chan_expr
}

pub struct Expr {
	kind    ExprKind
	pos     w.Pos
	is_none bool // `true` == this a `none` literal
	data    ExprData
}

// is_error_call returns `true` when `e` is a call to the builtin `error(...)`.
pub fn (a &Ast) is_error_call(e Expr) bool {
	if e.kind != .call {
		return false
	}
	callee := a.expr(e.data.call.left)
	return callee.kind == .ident && callee.data.ident.value == w.c_builtin_error_ident
}

// `if <expr> { <stmt> }`
// `match <expr> { <case_val> { <stmt> } ... [else { <stmt> }] }`
// When is_expr == true, used as expression: `x :: if <expr> { <expr> } else { <expr> }`
pub struct IfExprData {
	is_expr      bool // true when used as expression (requires else)
	match_expr   ExprId // original match subject or `c_nothing` for regular if
	cond         ExprId
	body         StmtId
	elseif       []ElseIf
	else_id      StmtId // 0 = no else
	unwrap_ident string // `x` in `if x := f() {`, empty if `none`
}

pub struct ElseIf {
	pos     w.Pos
	prelude []StmtId // for stmts that should be injected before `cond` (useful for "temp" variables)
	cond    ExprId
	body    StmtId
}

// is_untyped_int_literal returns `true` if `id` is an *untyped* integer literal.
pub fn (a &Ast) is_untyped_int_literal(id ExprId) bool {
	if id == c_nothing {
		return false
	}
	expr := a.expr(id)
	if expr.kind == .prefix {
		if expr.data.prefix.operator.kind != .dash {
			return false
		}
		right := a.expr(expr.data.prefix.right)
		if right.kind == .basic_lit {
			return right.data.lit.lit_kind == .integer && right.data.lit.lit_type == .unknown
		}
		return false
	}
	if expr.kind == .basic_lit {
		return expr.data.lit.lit_kind == .integer && expr.data.lit.lit_type == .unknown
	}
	return false
}

// can_be_used_at_compile_time returns `true` if `id` can (should be able to) be reduced to a constant value at compile time.
pub fn (a &Ast) can_be_used_at_compile_time(id ExprId) bool {
	if id == c_nothing {
		return false
	}
	e := a.expr(id)
	match e.kind {
		.basic_lit {
			return match e.data.lit.lit_kind {
				.integer, .float, .bool, .rune { true }
				.string, .cstring { e.data.lit.hints.has(.compile_time_const) }
			}
		}
		.comptime_expr {
			return true
		}
		.group, .cast_expr {
			return a.can_be_used_at_compile_time(e.data.group.left)
		}
		.prefix {
			return a.can_be_used_at_compile_time(e.data.prefix.right)
		}
		.infix {
			return a.can_be_used_at_compile_time(e.data.infix.left) && a.can_be_used_at_compile_time(e.data.infix.right)
		}
		else {}
	}
	return false
}

@[params]
pub struct LookupIdentConfig {
	ignore_decls bool // ignore `DeclStmt`/`FnExpr` "name" `ident`s (`x` in `x :: fn() {}`)
}

pub fn (a &Ast) expr_lookup_ident(id ExprId, ident string, cfg LookupIdentConfig) ExprId {
	if id == c_nothing {
		return c_nothing
	}
	e := a.expr(id)
	if e.kind == .ident {
		if e.data.ident.value == ident {
			return id
		}
		return c_nothing
	}
	if e.kind == .string_inter {
		for _, expr_id in a.sinter_data(e).exprs {
			found := a.expr_lookup_ident(expr_id, ident, cfg)
			if found != c_nothing {
				return found
			}
		}
		return a.expr_lookup_ident(a.sinter_data(e).at_expr, ident, cfg)
	}
	if e.kind == .infix || e.kind == .assign {
		found := a.expr_lookup_ident(e.data.infix.left, ident, cfg)
		if found != c_nothing {
			return found
		}
		return a.expr_lookup_ident(e.data.infix.right, ident, cfg)
	}
	if e.kind == .prefix {
		return a.expr_lookup_ident(e.data.prefix.right, ident, cfg)
	}
	if e.kind == .call {
		found := a.expr_lookup_ident(e.data.call.left, ident, cfg)
		if found != c_nothing {
			return found
		}
		for _, arg in e.data.call.exprs {
			afound := a.expr_lookup_ident(arg, ident, cfg)
			if afound != c_nothing {
				return afound
			}
		}
		return a.stmt_lookup_ident(e.data.call.or_block, ident, cfg)
	}
	if e.kind == .index {
		found := a.expr_lookup_ident(e.data.index.left, ident, cfg)
		if found != c_nothing {
			return found
		}
		ifound := a.expr_lookup_ident(e.data.index.right, ident, cfg)
		if ifound != c_nothing {
			return ifound
		}
		return a.stmt_lookup_ident(e.data.index.or_block, ident, cfg)
	}
	if e.kind == .member {
		return a.expr_lookup_ident(e.data.ident.left, ident, cfg)
	}
	if e.kind == .group || e.kind == .cast_expr {
		return a.expr_lookup_ident(e.data.group.left, ident, cfg)
	}
	if e.kind == .fn_expr {
		if !cfg.ignore_decls && a.fn_data(e).value == ident {
			return id
		}
		return a.stmt_lookup_ident(a.fn_data(e).body, ident, cfg)
	}
	if e.kind == .struct_init {
		for _, kv in e.data.struct_ini.kvs {
			found := a.expr_lookup_ident(kv.value, ident, cfg)
			if found != c_nothing {
				return found
			}
		}
		return c_nothing
	}
	if e.kind == .array_init {
		ai := e.data.array_ini
		for _, expr_id in ai.exprs {
			found := a.expr_lookup_ident(expr_id, ident, cfg)
			if found != c_nothing {
				return found
			}
		}
		for _, field_id in [4]ExprId{ai.len_id, ai.cap_id, ai.init_id, ai.alloc_id} {
			ffound := a.expr_lookup_ident(field_id, ident, cfg)
			if ffound != c_nothing {
				return ffound
			}
		}
		return c_nothing
	}
	if e.kind == .map_init {
		for _, kv in e.data.map_ini.kvs {
			kfound := a.expr_lookup_ident(kv.key, ident, cfg)
			if kfound != c_nothing {
				return kfound
			}
			vfound := a.expr_lookup_ident(kv.value, ident, cfg)
			if vfound != c_nothing {
				return vfound
			}
		}
		return c_nothing
	}
	if e.kind == .if_expr {
		found := a.expr_lookup_ident(e.data.if.cond, ident, cfg)
		if found != c_nothing {
			return found
		}
		bfound := a.stmt_lookup_ident(e.data.if.body, ident, cfg)
		if bfound != c_nothing {
			return bfound
		}
		for _, ei in e.data.if.elseif {
			cfound := a.expr_lookup_ident(ei.cond, ident, cfg)
			if cfound != c_nothing {
				return cfound
			}
			ebfound := a.stmt_lookup_ident(ei.body, ident, cfg)
			if ebfound != c_nothing {
				return ebfound
			}
		}
		return a.stmt_lookup_ident(e.data.if.else_id, ident, cfg)
	}
	if e.kind == .comptime_expr {
		return a.expr_lookup_ident(e.data.ct.left, ident, cfg)
	}
	return c_nothing
}

pub fn (a &Ast) expr_scope_string(ts &types.Types, id ExprId, al mem.Allocator) string {
	b := strings.new_builder(32, al)
	a.write_expr_scope_string(b, ts, id)
	out := b.clone(al)
	b.free()
	return out
}

// write_expr_scope_string writes the scope string of expression `id` to `b`.
fn (a &Ast) write_expr_scope_string(b &strings.Builder, ts &types.Types, id ExprId) {
	e := a.expr(id)
	match e.kind {
		.error_expr {
			b.write_string('(undefined expression)')
		}
		.nil_lit {
			b.write_string('nil')
		}
		.basic_lit {
			k := e.data.lit.lit_kind
			if k == .integer || k == .float || k == .bool {
				b.write_string(e.data.lit.value)
			} else if k == .string {
				b.write_string(e.data.lit.delim)
				b.write_string(e.data.lit.value)
				b.write_string(e.data.lit.delim)
			} else if k == .cstring {
				b.write_string('c')
				b.write_string(e.data.lit.delim)
				b.write_string(e.data.lit.value)
				b.write_string(e.data.lit.delim)
			} else {
				b.write_string('`')
				b.write_string(e.data.lit.value)
				b.write_string('`')
			}
		}
		.string_inter {
			b.write_string(a.sinter_data(e).delim)
			if a.sinter_data(e).strs.len > 0 {
				b.write_string(a.sinter_data(e).strs[0])
			}
			for i, expr_id in a.sinter_data(e).exprs {
				b.write_string('\${')
				a.write_expr_scope_string(b, ts, expr_id)
				b.write_string('}')
				if i + 1 < a.sinter_data(e).strs.len {
					b.write_string(a.sinter_data(e).strs[i + 1])
				}
			}
			b.write_string(a.sinter_data(e).delim)
		}
		.struct_init {
			b.write_string(e.data.struct_ini.value)
			b.write_string('{')
			for i, kv_pair in e.data.struct_ini.kvs {
				if i > 0 {
					b.write_string(', ')
				}
				a.write_expr_scope_string(b, ts, kv_pair.key)
				b.write_string(': ')
				a.write_expr_scope_string(b, ts, kv_pair.value)
			}
			b.write_string('}')
		}
		.array_init {
			b.write_string('([')
			for i, expr_id in e.data.array_ini.exprs {
				if i > 0 {
					b.write_string(', ')
				}
				a.write_expr_scope_string(b, ts, expr_id)
			}
			b.write_string('])')
		}
		.map_init {
			b.write_string('(#{')
			for i, kv_pair in e.data.map_ini.kvs {
				if i > 0 {
					b.write_string(', ')
				}
				a.write_expr_scope_string(b, ts, kv_pair.key)
				b.write_string(': ')
				a.write_expr_scope_string(b, ts, kv_pair.value)
			}
			b.write_string('})')
		}
		.ident {
			b.write_string(e.data.ident.value)
		}
		.infix, .assign {
			b.write_string('(')
			a.write_expr_scope_string(b, ts, e.data.infix.left)
			b.write_string(' ')
			b.write_string(e.data.infix.operator.lexeme)
			b.write_string(' ')
			a.write_expr_scope_string(b, ts, e.data.infix.right)
			b.write_string(')')
		}
		.prefix {
			b.write_string('(')
			b.write_string(e.data.prefix.operator.lexeme)
			a.write_expr_scope_string(b, ts, e.data.prefix.right)
			b.write_string(')')
		}
		.call {
			b.write_string('(')
			a.write_expr_scope_string(b, ts, e.data.call.left)
			b.write_string('(')
			for _, arg_id in e.data.call.exprs {
				b.write_string('(')
				a.write_expr_scope_string(b, ts, arg_id)
				b.write_string(')')
			}
			b.write_string('))')
		}
		.index {
			b.write_string('(')
			a.write_expr_scope_string(b, ts, e.data.index.left)
			b.write_string('[')
			a.write_expr_scope_string(b, ts, e.data.index.right)
			b.write_string('])')
		}
		.member {
			b.write_string('(')
			a.write_expr_scope_string(b, ts, e.data.ident.left)
			b.write_string('.')
			b.write_string(e.data.ident.value)
			b.write_string(')')
		}
		.group {
			b.write_string('(')
			a.write_expr_scope_string(b, ts, e.data.group.left)
			b.write_string(')')
		}
		.fn_expr {
			f := a.fn_data(e)
			b.write_string('fn')
			if f.is_method {
				b.write_string(' (')
				b.write_string(f.params[0].ident)
				b.write_string(' ')
				b.write_string(ts.ident(f.params[0].tid))
				b.write_string(')')
			}
			if f.captures.len > 0 {
				b.write_string(' [')
				for i, capture in f.captures {
					if i > 0 {
						b.write_string(', ')
					}
					b.write_string(capture)
				}
				b.write_string(']')
			}
			b.write_string(' ')
			if !f.is_anonymous {
				b.write_string(f.value)
			}
			b.write_string('(')
			first := if f.is_method { 1 } else { 0 }
			for i, param in f.params {
				if i < first {
					continue
				}
				if i > first {
					b.write_string(', ')
				}
				b.write_string(param.ident)
				b.write_string(' ')
				type_ident := ts.ident(param.tid)
				if param.is_variadic && type_ident.starts_with('[]') {
					b.write_string('...')
					b.write_string(w.str_view(type_ident, 2, int(type_ident.len)))
				} else {
					b.write_string(type_ident)
				}
			}
			b.write_string(')')
			if f.return_tid != types.c_tid_nothing {
				b.write_string(' ')
				b.write_string(ts.ident(f.return_tid))
			}
			b.write_string(' { ')
			a.write_stmt_scope_string(b, ts, f.body)
			b.write_string(' }')
		}
		.comptime_expr {
			b.write_string('(\$')
			b.write_string(ct_ident_name(e.data.ct.ct_ident))
			b.write_string(' ')
			a.write_expr_scope_string(b, ts, e.data.ct.left)
			b.write_string(')')
		}
		.context_expr {
			b.write_string('context')
		}
		.enum_value {
			b.write_string('.')
			b.write_string(e.data.ident.value)
		}
		.comptime_const {
			b.write_string('@')
			b.write_string(e.data.ct_const.namespace)
			b.write_string('.')
			b.write_string(e.data.ct_const.value)
		}
		.cast_expr {
			b.write_string(ts.ident(e.data.group.tid))
			b.write_string('(')
			a.write_expr_scope_string(b, ts, e.data.group.left)
			b.write_string(')')
		}
		.if_expr {
			if e.data.if.match_expr != c_nothing {
				b.write_string('match (')
				a.write_expr_scope_string(b, ts, e.data.if.match_expr)
				b.write_string(') { ')
				a.write_expr_scope_string(b, ts, e.data.if.cond)
				b.write_string(' { ')
				a.write_stmt_scope_string(b, ts, e.data.if.body)
				b.write_string(' } ')
				for _, elif in e.data.if.elseif {
					a.write_expr_scope_string(b, ts, elif.cond)
					b.write_string(' { ')
					a.write_stmt_scope_string(b, ts, elif.body)
					b.write_string(' } ')
				}
				if e.data.if.else_id != c_nothing {
					b.write_string('else { ')
					a.write_stmt_scope_string(b, ts, e.data.if.else_id)
					b.write_string(' }')
				}
				b.write_string('}')
			} else {
				b.write_string('if (')
				a.write_expr_scope_string(b, ts, e.data.if.cond)
				b.write_string(') { ')
				a.write_stmt_scope_string(b, ts, e.data.if.body)
				b.write_string(' } ')
				for _, elif in e.data.if.elseif {
					b.write_string('else if (')
					a.write_expr_scope_string(b, ts, elif.cond)
					b.write_string(') { ')
					a.write_stmt_scope_string(b, ts, elif.body)
					b.write_string(' } ')
				}
				if e.data.if.else_id != c_nothing {
					b.write_string('else { ')
					a.write_stmt_scope_string(b, ts, e.data.if.else_id)
					b.write_string(' }')
				}
			}
		}
		.mark {
			b.write_string('<')
			b.write_string(mark_kind_name(e.data.mark.mark_kind))
			b.write_string('>')
		}
		.chan_expr {
			b.write_string('<chan>')
		}
	}
}

// expr_kind_name returns the host's `ast.Expr` variant name of `k` (V's `Expr.type_name()`).
pub fn expr_kind_name(k ExprKind) string {
	return match k {
		.error_expr { 'ErrorExpr' }
		.nil_lit { 'NilExpr' }
		.basic_lit { 'BasicLitExpr' }
		.string_inter { 'StringInterLitExpr' }
		.struct_init { 'UnionOrStructInitExpr' }
		.array_init { 'ArrayInitExpr' }
		.map_init { 'MapInitExpr' }
		.ident { 'IdentExpr' }
		.infix { 'InfixExpr' }
		.prefix { 'PrefixExpr' }
		.assign { 'AssignExpr' }
		.fn_expr { 'FnExpr' }
		.call { 'CallExpr' }
		.index { 'IndexExpr' }
		.member { 'MemberExpr' }
		.group { 'GroupExpr' }
		.comptime_expr { 'CompTimeExpr' }
		.context_expr { 'ContextExpr' }
		.enum_value { 'EnumValueExpr' }
		.cast_expr { 'CastExpr' }
		.comptime_const { 'CompTimeConstExpr' }
		.if_expr { 'IfExpr' }
		.mark { 'MarkExpr' }
		.chan_expr { 'ChanExpr' }
	}
}

// ct_ident_name returns the `$<ident>` keyword of `k`, as the host's `w.CompileTimeIdent` prints.
pub fn ct_ident_name(k CompileTimeIdent) string {
	return match k {
		.import { 'import' }
		.load { 'load' }
		.code { 'code' }
		.run { 'run' }
		.if { 'if' }
		.system_library { 'system_library' }
		.library { 'library' }
		.foreign { 'foreign' }
		.sizeof { 'sizeof' }
		.offsetof { 'offsetof' }
		.println { 'println' }
		.print { 'print' }
		.eprintln { 'eprintln' }
		.eprint { 'eprint' }
		.error { 'error' }
		.c { 'c' }
		.flag { 'flag' }
		.returned { 'returned' }
		.typeof { 'typeof' }
		.for { 'for' }
		.to { 'to' }
	}
}

// mark_kind_name returns the name of mark kind `k`, as the host's `MarkKind` prints.
fn mark_kind_name(k MarkKind) string {
	return match k {
		.deleted { 'deleted' }
		.context_init_end { 'context_init_end' }
		.builtin_end { 'builtin_end' }
	}
}

// expr_type_name returns the host's `type_name()` of an expression of kind `k` (e.g. `w.ast.IdentExpr`).
pub fn expr_type_name(k ExprKind) string {
	return match k {
		.error_expr { 'w.ast.ErrorExpr' }
		.nil_lit { 'w.ast.NilExpr' }
		.basic_lit { 'w.ast.BasicLitExpr' }
		.string_inter { 'w.ast.StringInterLitExpr' }
		.struct_init { 'w.ast.UnionOrStructInitExpr' }
		.array_init { 'w.ast.ArrayInitExpr' }
		.map_init { 'w.ast.MapInitExpr' }
		.ident { 'w.ast.IdentExpr' }
		.infix { 'w.ast.InfixExpr' }
		.prefix { 'w.ast.PrefixExpr' }
		.assign { 'w.ast.AssignExpr' }
		.fn_expr { 'w.ast.FnExpr' }
		.call { 'w.ast.CallExpr' }
		.index { 'w.ast.IndexExpr' }
		.member { 'w.ast.MemberExpr' }
		.group { 'w.ast.GroupExpr' }
		.comptime_expr { 'w.ast.CompTimeExpr' }
		.context_expr { 'w.ast.ContextExpr' }
		.enum_value { 'w.ast.EnumValueExpr' }
		.cast_expr { 'w.ast.CastExpr' }
		.comptime_const { 'w.ast.CompTimeConstExpr' }
		.if_expr { 'w.ast.IfExpr' }
		.mark { 'w.ast.MarkExpr' }
		.chan_expr { 'w.ast.ChanExpr' }
	}
}

pub struct ErrorData {
	origin string
	text   string
}

pub enum BasicLitKind {
	integer // 1, 0xff, 0b1010, 0o755, 1_000
	float // 1.0, 1e10
	string // 'hello' / "world"
	cstring // c'foo' (null-terminated &char pointer)
	bool // true / false
	rune // `a`, `🌍`, `\n`
}

// ('/")<literal>('/")
pub struct BasicLitData {
	lit_kind BasicLitKind
	value    string
	lit_type types.Prim // NOTE: the final, CAT resolved, type
	// fields for strings and C strings
	raw      string // as in source (between delimiters)
	delim    string = "'"
	is_raw   bool // `r'...'`
	hints    w.Hints
}

// 'pre${exprs[0]}mid${exprs[1]}post' string interpolation literal.
pub struct StringInterData {
	delim       string = "'"
	scope_id    string
	strs        []string
	raws        []string
	exprs       []ExprId
	fmts        []string
	at_expr     ExprId // `@(<expr>)` postfix for passing an explicit allocator for the interpolation intermediates
	is_comptime bool // `@comptime` postfix in `'${constant}'@comptime`
	is_temp     bool // `@temp` (for `.fmt` mode). NOTE: `@temp` parses to `@(context.temp_allocator)` and live in `at_expr`
	is_error    bool // `@error` (for `.fmt` mode). NOTE: `@error` parses to `@(context.error_allocator)` and live in `at_expr`
}

// <type_ident>{...}
pub struct StructInitData {
	value           string
	is_union        bool
	kvs             []KeyValue
	origin_scope_id string // NOTE: only has value != '' when it is from a module e.g.: `mod.<type_ident>{...}`
	poly_args       []types.TypeId // `.<T, ...>` arguments
}

// at_allocator_field returns the `@allocator:` init field if present, `none otherwise.
pub fn (a &Ast) at_allocator_field(sie Expr) ?KeyValue {
	for _, kv in sie.data.struct_ini.kvs {
		key := a.expr(kv.key)
		if key.kind == .ident {
			if key.data.ident.value == w.c_at_allocator_key {
				return kv
			}
		}
	}
	return none
}

// spread_field returns a `...<expr>` init field if present, `none otherwise.
pub fn (a &Ast) spread_field(sie Expr) ?KeyValue {
	for _, kv in sie.data.struct_ini.kvs {
		key := a.expr(kv.key)
		if key.kind == .ident {
			if key.data.ident.value == w.c_spread_init_key {
				return kv
			}
		}
	}
	return none
}

// delete_spread_field deletes the first `...<expr>` init field found.
// NOTE: port: the host mutates the init in place, the port's `Expr` is a value and comes back updated
pub fn (a &Ast) delete_spread_field(sie Expr) Expr {
	for i, kv in sie.data.struct_ini.kvs {
		key := a.expr(kv.key)
		if key.kind == .ident {
			if key.data.ident.value == w.c_spread_init_key {
				a.delete_expr(kv.key)
				out := sie
				out.data.struct_ini.kvs = sie.data.struct_ini.kvs.clone(a.allocator)
				out.data.struct_ini.kvs.delete(i)
				return out
			}
		}
	}
	return sie
}

pub fn (a &Ast) has_field(sie Expr, ident string) bool {
	for _, field in sie.data.struct_ini.kvs {
		key := a.expr(field.key)
		if key.kind == .ident {
			if key.data.ident.value == ident {
				return true
			}
		}
	}
	return false
}

// NOTE: port: the host mutates the init in place, the port's `Expr` is a value and comes back updated
pub fn (a &Ast) add_field(sie Expr, ident string, scope_id string, expr ExprId) Expr {
	assert ident != ''
	assert a.has_field(sie, ident) == false
	out := sie
	out.data.struct_ini.kvs = sie.data.struct_ini.kvs.clone(a.allocator)
	out.data.struct_ini.kvs << gen_string_key_value_expr(a, ident, scope_id, expr)
	return out
}

// []<Type>{...}
// [<length expr>]<Type>{...} (<expr> for fixed-size arrays)
pub struct ArrayInitData {
	tid      types.TypeId
	exprs    []ExprId
	init_id  ExprId // 0 = none
	cap_id   ExprId // 0 = none
	len_id   ExprId
	alloc_id ExprId // 0 = none, the `@allocator:` field for `[]<Type>{...}`
	is_fixed bool // `true` for `[<length expr>]<Type>{...}`, `false` for `[]<Type>{...}` or short `[1, 2]`
}

// #[<stuff...>] or #{<stuff...>}
pub struct MapInitData {
	key_tid   types.TypeId
	value_tid types.TypeId
	kvs       []KeyValue
	alloc_id  ExprId
}

pub fn gen_string_key_value_expr(a &Ast, ident string, scope_id string, value ExprId) KeyValue {
	return KeyValue{
		key:   a.make_expr(Expr{
			kind: .ident
			data: ExprData{
				ident: IdentData{
					value:    ident
					scope_id: scope_id
				}
			}
		})
		value: value
	}
}

pub struct KeyValue {
	key   ExprId
	value ExprId
}

// <value>
// <left>.<ident>
pub struct IdentData {
	value     string
	scope_id  string
	left      ExprId
	dyn_ident ExprId // 0 = none, the `<expr>` of comptime dynamic member access `x.$(<expr>)`
}

//
// Complex expressions
//

// 10 + 5 * 2 (`<expr> + <expr> * <expr>`)
// `a = b + 5`, `a += c + 2` etc.
pub struct InfixData {
	left     ExprId // assigned
	operator token.Token
	right    ExprId
	src_op   token.Token // `fmt` helper to know if this came from `x++`, `x--` etc.
}

// <-/!><expr>
pub struct PrefixData {
	operator token.Token
	right    ExprId
}

// fn<ident>([<captures>])(<params>) <type> <{<body>}>
pub struct FnExprData {
	value          string
	body           StmtId
	scope_id       string
	params         []FnParam
	captures       []string
	is_method      bool // if `true`, the first `FnParam` will be the receiver
	is_anonymous   bool // `true` for `fn() ... { ... }`)
	is_pub         bool // `true` if declared `pub`
	return_tid     types.TypeId
	// `$foreign <lib> [<symbol>]`
	foreign_lib    string // the `<lib>` from `$foreign <lib>`
	foreign_symbol string // the `<symbol>` from `$foreign <lib> [<symbol>]`. empty when the W identifier is used as the symbol
	foreign_getter bool // `true` if declared as `$foreign <lib> fn '<getter>'` // TODO: a keeper? Nice for certain C interop (like errno) :/
	attributes     [4]Attribute
	modify_body    StmtId // `$modify { ... }` block between signature and body (polymorphic fns only)
	poly_params    []PolyParamDecl // `fn f.<$T>()`
}

// fn_scope_id returns the fn's own scope id, `<scope>.<Receiver>.<ident>` for methods. A `&`
// primitive/void receiver keeps its `&` depth (`&u8`), like the host's `method_receiver_ident`.
// NOTE: port: the host's `FnExpr.scope_id()` (with `scope_type_key`)
pub fn fn_scope_id(ts &types.Types, fd &FnExprData) string {
	if fd.is_method && fd.params.len > 0 {
		tid := fd.params[0].tid
		rec := ts.get(tid)
		recv_ident := if rec.refs > 0 && (rec.kind == .primitive || rec.kind == .void_type || rec.kind == .nil_type) {
			ts.ident(tid)
		} else {
			instance_key_ident(ts, ts.with_refs(tid, 0))
		}
		return ts.intern('${fd.scope_id}.${recv_ident}.${fd.value}'@(ts.base_allocator))
	}
	return ts.intern('${fd.scope_id}.${fd.value}'@(ts.base_allocator))
}

// instance_key_ident composes `Box.<int>` from a `.<...>` instance receiver reference -
// `ident` drops the arguments and would key every instance of one template the same.
// A container of an instance composes the instance name in (`[]Box.<int>`, `[2]Box.<int>`).
pub fn instance_key_ident(ts &types.Types, tid types.TypeId) string {
	rec := ts.get(tid)
	if rec.kind == .array && rec.refs == 0 {
		return ts.intern('[]${instance_key_ident(ts, rec.data.wrap.value_type)}'@(ts.base_allocator))
	}
	if rec.kind == .fixed_array && rec.refs == 0 {
		return ts.intern('[${rec.data.fa.len}]${instance_key_ident(ts, rec.data.fa.value_type)}'@(ts.base_allocator))
	}
	if (rec.kind != .tref && rec.kind != .deferred) || rec.data.type_name.poly_args.len == 0 {
		return ts.ident(tid)
	}
	out := '${ts.bare_ident(tid)}.<' // interim scratch, the final key interns below
	for i, pa in rec.data.type_name.poly_args {
		if i > 0 {
			grown := '${out}, '
			context.@allocator.free(out.str)
			out = grown
		}
		with_arg := '${out}${ts.ident(pa)}'
		context.@allocator.free(out.str)
		out = with_arg
	}
	closed := '${out}>'@(ts.base_allocator)
	context.@allocator.free(out.str)
	return ts.intern(closed)
}

// fn_expr_type returns the fn type of the fn expression `fe`.
// NOTE: port: the host's `FnExpr.type()` returns it by value, the port registers it in `ts`
pub fn fn_expr_type(ts &types.Types, fd &FnExprData) types.TypeId {
	params := []types.ParamRec{cap: fd.params.len, @allocator: ts.allocator}
	for _, p in fd.params {
		params << types.ParamRec{
			ident:       p.ident
			tid:         p.tid
			is_variadic: p.is_variadic
		}
	}
	return ts.add_fn(params, fd.return_tid, 0)
}

pub struct FnParam {
	pos         w.Pos
	ident       string
	tid         types.TypeId
	is_variadic bool // `true` for `ident ...Type` (var arg)
}

// <callee>(<args>)
pub struct CallData {
	left                 ExprId
	exprs                []ExprId
	scope_id             string // the scope id of the call *itself* e.g. `global.main` (if called in script with no main()) or `global.main.main` (if called inside a function called `main`)
	or_block             StmtId // `or { ... }`
	propagate            bool // `f()!` / `f()?` bubble error/none up
	poly_args            []types.TypeId // `.<T, ...>` arguments
	is_spawn             bool // `true` if `spawn <call>` is used
	thread_tid           types.TypeId // (`async`) `thread` type that the `spawn`ed call return, 0 = unresolved
	// CAT optimization help
	is_receiver_injected bool // `true` if CAT sat method receiver in `exprs[0]`
	is_args_rewritten    bool // `true` if CAT argument rewrites are done (optimization)
}

// <left>[<index>] [or { <block> }]
pub struct IndexData {
	left       ExprId
	right      ExprId
	or_block   StmtId // 0 = no `or { }` block
	is_checked bool // CAT checked bounds
}

// left_most returns the expression "to the left most of" `id`.
// left_most is used for walking e.g. MemberExpr (`<ident>.field.field.method()`) backwards.
pub fn (a &Ast) left_most(id ExprId) ExprId {
	e := a.expr(id)
	if e.kind == .group {
		return a.left_most(e.data.group.left)
	}
	if e.kind == .member {
		return a.left_most(e.data.ident.left)
	}
	return id
}

// member_ident_path returns the dotted path of an `a.b.c` chain of idents.
// member_ident_path returns `none` for invalid chains or chains that has mixed in calls() etc.
// NOTE: port: the path is allocated with `al` and the caller owns it, the host uses the GC
pub fn (a &Ast) member_ident_path(id ExprId, al mem.Allocator) ?string {
	e := a.expr(id)
	if e.kind == .ident {
		return '${e.data.ident.value}'@(al)
	}
	if e.kind == .member {
		left := a.member_ident_path(e.data.ident.left, al) or { return none }
		path := '${left}.${e.data.ident.value}'@(al)
		al.free(left.str)
		return path
	}
	if e.kind == .index {
		if e.data.index.or_block != c_nothing {
			return none
		}
		index := a.expr(e.data.index.right)
		index_key := if index.kind == .ident {
			index.data.ident.value
		} else if index.kind == .basic_lit && index.data.lit.lit_kind == .integer {
			index.data.lit.value
		} else {
			return none
		}
		left := a.member_ident_path(e.data.index.left, al) or { return none }
		path := '${left}[${index_key}]'@(al)
		al.free(left.str)
		return path
	}
	return none
}

// (<expr)
// <Type>(<expr>) type cast (`i16(x)`, `u32(42)`, &void(s), &Struct(s)).
pub struct GroupData {
	left         ExprId
	tid          types.TypeId
	is_generated bool // `true` for CAT generated casts TODO: should not be necessary to exempt from cast checks :(
}

pub enum CompileTimeIdent {
	import
	load
	code
	run
	if
	system_library
	library
	foreign
	sizeof
	offsetof
	println
	print
	eprintln
	eprint
	error
	c
	flag
	returned
	typeof
	for
	to
}

// $<ident> <expr>
pub struct ComptimeExprData {
	ct_ident  CompileTimeIdent
	left      ExprId
	poly_args []types.TypeId // `.<T>` argument of `$to.<T>(<ptr>)` (only needed for fmt?)
}

// @<namespace>.<ident> (e.g., @os.linux, @arch.amd64, @code.line)
pub struct ComptimeConstData {
	namespace string // "os", "arch", "code"
	value     string // "linux", "amd64", "line"
}

pub fn expr_literal_string(e Expr) ?string {
	if e.kind == .basic_lit {
		return e.data.lit.value
	}
	if e.kind == .nil_lit {
		return 'nil'
	}
	return none
}

// NOTE: port: the host takes the type by value, the port threads the registry and the TypeId
pub fn type_default_value_expr(a &Ast, ts &types.Types, tid types.TypeId, origin_scope_id string) ExprId {
	assert origin_scope_id != ''
	if ts.is_ref(tid) {
		return a.make_expr(Expr{
			kind: .nil_lit
		})
	}
	rec := ts.get(tid)
	if rec.kind == .primitive {
		prim := rec.data.prim.prim
		if types.prim_is_float(prim) || prim == .untyped_float {
			return a.make_expr(Expr{
				kind: .basic_lit
				data: ExprData{
					lit: BasicLitData{
						lit_kind: .float
						value:    '0.0'
					}
				}
			})
		}
		if prim == .bool || prim == .untyped_bool {
			return a.make_expr(Expr{
				kind: .basic_lit
				data: ExprData{
					lit: BasicLitData{
						lit_kind: .bool
						value:    'false'
					}
				}
			})
		}
		return a.make_expr(Expr{
			kind: .basic_lit
			data: ExprData{
				lit: BasicLitData{
					lit_kind: .integer
					value:    '0'
				}
			}
		})
	}
	if rec.kind == .string_type {
		return a.make_expr(Expr{
			kind: .basic_lit
			data: ExprData{
				lit: BasicLitData{
					lit_kind: .string
					value:    ''
				}
			}
		})
	}
	if rec.kind == .rune_type {
		return a.make_expr(Expr{
			kind: .basic_lit
			data: ExprData{
				lit: BasicLitData{
					lit_kind: .rune
					value:    ''
				}
			}
		})
	}
	if rec.kind == .fn_type {
		return a.make_expr(Expr{
			kind: .nil_lit
		})
	}
	if rec.kind == .alias_type {
		return type_default_value_expr(a, ts, rec.data.al.value_type, origin_scope_id)
	}
	if rec.kind == .fixed_array {
		if rec.data.fa.len < 0 {
			// NOTE: quirk: a fixed array inferred during comptime may not yet have resolved (`len < 0`, `cap: -1`) currently panics
			// So we return an empty fixed size array init. `resolve_fixed_array_sizes` *should* correct the sizes once they are known
			return a.make_expr(Expr{
				kind: .array_init
				data: ExprData{
					array_ini: ArrayInitData{
						tid:      tid
						is_fixed: true
					}
				}
			})
		}
		elems := []ExprId{cap: rec.data.fa.len, @allocator: a.allocator}
		for _ in 0..rec.data.fa.len {
			elems << type_default_value_expr(a, ts, rec.data.fa.value_type, origin_scope_id)
		}
		len_id := a.make_expr(Expr{
			kind: .basic_lit
			data: ExprData{
				lit: BasicLitData{
					lit_kind: .integer
					value:    '${rec.data.fa.len}'
				}
			}
		})
		return a.make_expr(Expr{
			kind: .array_init
			data: ExprData{
				array_ini: ArrayInitData{
					tid:      tid
					is_fixed: true
					exprs:    elems
					len_id:   len_id
				}
			}
		})
	}
	if rec.kind == .array {
		// NOTE: `len` is left unset (`c_nothing`) CAT should desugar as an empty `[]<Type>{}`. `tid` is the array element/value type
		return a.make_expr(Expr{
			kind: .array_init
			data: ExprData{
				array_ini: ArrayInitData{
					tid:      rec.data.wrap.value_type
					is_fixed: false
				}
			}
		})
	}
	if rec.kind == .map_type {
		// NOTE: empty map `#[K]V{}`. CAT should desugar it to `__new_map(...)`
		return a.make_expr(Expr{
			kind: .map_init
			data: ExprData{
				map_ini: MapInitData{
					key_tid:   rec.data.mp.key_type
					value_tid: rec.data.mp.value_type
				}
			}
		})
	}
	if rec.kind == .struct_type || rec.kind == .union_type {
		// NOTE: CAT's `fill_union_or_struct_init_defaults` should handle the empty body.
		return a.make_expr(Expr{
			kind: .struct_init
			data: ExprData{
				struct_ini: StructInitData{
					value:           rec.data.st.ident
					is_union:        rec.kind == .union_type
					origin_scope_id: origin_scope_id
				}
			}
		})
	}
	if rec.kind == .deferred {
		panic('(${@code.file}:${@code.line}) Field type "Deferred" is not resolved yet, so it can not get a default value. ${ts.ident(tid)}')
	}
	if rec.kind == .tref {
		panic('(${@code.file}:${@code.line}) Field type "TRef" must be resolved (e.g. via `Facts.resolve_type(t, key, alias: true)`) before reaching here. ${ts.ident(tid)}')
	}
	return a.make_expr(Expr{
		kind: .nil_lit
	})
}

pub enum ChanExprKind {
	init // `chan T{cap: n}`
	pop // `<-ch`
	push // `ch <- x`
	select // `select { ... }`
}

pub enum SelectBranchKind {
	pop_decl // `x := <-ch {`
	pop_assign // `x = <-ch {`
	push // `ch <- x {`
	timeout // `<expr> {`
	else // `else {`
}

pub struct SelectBranch {
	pos   w.Pos
	kind  SelectBranchKind
	ident string // `x` of `x := <-ch {`
	left  ExprId // `x` of `x = <-ch {`
	expr  ExprId // `.pop`/`.push` `.chan_expr` or timeout expression
	body  StmtId
}

pub struct ChanData {
	chan_kind ChanExprKind
	elem_tid  types.TypeId // `.init`
	cap_id    ExprId // `.init`, 0 = none
	left      ExprId // `.push` channel
	right     ExprId // `.pop` channel, `.push` value
	or_block  StmtId
	propagate bool
	branches  []SelectBranch // `.select`
}

// or_block_of returns `or { }` block of call `expr` or of call assigned by `expr`, or `c_nothing`.
pub fn (a &Ast) or_block_of(expr Expr) StmtId {
	if expr.kind == .call {
		return expr.data.call.or_block
	}
	if expr.kind == .assign {
		right := a.expr(expr.data.infix.right)
		if right.kind == .call {
			return right.data.call.or_block
		}
	}
	return c_nothing
}

// is_value_param returns `true` if `name` is a value parameter like `\$N int` of `f`.
pub fn (f &FnExprData) is_value_param(name string) bool {
	for _, param in f.poly_params {
		if param.ident == name {
			return param.is_value
		}
	}
	return false
}
