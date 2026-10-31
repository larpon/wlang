// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import w
$import w.types

pub enum StmtKind {
	error_stmt
	assert_stmt
	print_stmt
	block
	expr_stmt
	decl
	for_stmt
	break_stmt
	continue_stmt
	return_stmt
	struct_decl
	enum_decl
	alias_decl
	semicolon
	comptime_stmt
	c_block
	import_stmt
	context_push
	defer_stmt
	mark // see `MarkKind`, e.g. `.deleted`
}

// StmtData is the tagged-union data of a `Stmt`; `Stmt.kind` selects the live member.
pub union StmtData {
	es          ExprStmtData // assert_stmt, expr_stmt, return_stmt
	print       PrintData // print_stmt
	block       BlockData // block
	decl        DeclData // decl
	for         ForData // for_stmt
	scoperef    ScopeRefData // break_stmt, continue_stmt
	struct_decl StructDeclDataId // struct_decl, `Ast.struct_decl_data`
	enum_decl   EnumDeclDataId // enum_decl, `Ast.enum_decl_data`
	alias_decl  AliasDeclData // alias_decl
	ct          ComptimeStmtData // comptime_stmt
	cblock      CBlockData // c_block
	import      ImportData // import_stmt
	defer       DeferData // context_push, defer_stmt
	mark        StmtMarkData // mark
}

pub struct Stmt {
	kind StmtKind
	pos  w.Pos
	data StmtData
}

pub enum LoopStyle {
	for
	while
	for_in_range
	for_in_array
}

// NOTE: port: returns the found ExprId (`c_nothing` = not found), the host returns the `Expr`
pub fn (a &Ast) stmt_lookup_ident(sid StmtId, ident string, cfg LookupIdentConfig) ExprId {
	if sid == c_nothing {
		return c_nothing
	}
	s := a.stmt(sid)
	if s.kind == .assert_stmt {
		found := a.expr_lookup_ident(s.data.es.expr, ident, cfg)
		if found != c_nothing {
			return found
		}
		return a.expr_lookup_ident(s.data.es.message, ident, cfg)
	}
	if s.kind == .print_stmt {
		return a.expr_lookup_ident(s.data.print.expr, ident, cfg)
	}
	if s.kind == .block {
		for _, stmt_id in s.data.block.body {
			found := a.stmt_lookup_ident(stmt_id, ident, cfg)
			if found != c_nothing {
				return found
			}
		}
		return c_nothing
	}
	if s.kind == .expr_stmt {
		return a.expr_lookup_ident(s.data.es.expr, ident, cfg)
	}
	if s.kind == .decl {
		if !cfg.ignore_decls && s.data.decl.ident == ident {
			return s.data.decl.value
		}
		return a.expr_lookup_ident(s.data.decl.value, ident, cfg)
	}
	if s.kind == .for_stmt {
		found := a.stmt_lookup_ident(s.data.for.init, ident, cfg)
		if found != c_nothing {
			return found
		}
		for _, pid in s.data.for.prelude {
			pfound := a.stmt_lookup_ident(pid, ident, cfg)
			if pfound != c_nothing {
				return pfound
			}
		}
		cond_found := a.expr_lookup_ident(s.data.for.cond, ident, cfg)
		if cond_found != c_nothing {
			return cond_found
		}
		incr_found := a.expr_lookup_ident(s.data.for.incr, ident, cfg)
		if incr_found != c_nothing {
			return incr_found
		}
		return a.stmt_lookup_ident(s.data.for.stmt_body, ident, cfg)
	}
	if s.kind == .return_stmt {
		return a.expr_lookup_ident(s.data.es.expr, ident, cfg)
	}
	if s.kind == .defer_stmt || s.kind == .context_push {
		return a.stmt_lookup_ident(s.data.defer.stmt_body, ident, cfg)
	}
	return c_nothing
}

// scope_string returns the scope strings of the statements in `a.body`.
pub fn (a &Ast) scope_string(ts &types.Types, al mem.Allocator) string {
	b := strings.new_builder(64, al)
	for _, id in a.body {
		a.write_stmt_scope_string(b, ts, id)
	}
	out := b.clone(al)
	b.free()
	return out
}

// write_stmt_scope_string writes the scope string of statement `id` to `b`.
fn (a &Ast) write_stmt_scope_string(b &strings.Builder, ts &types.Types, id StmtId) {
	s := a.stmt(id)
	match s.kind {
		.error_stmt {
			b.write_string('(undefined statement)')
		}
		.assert_stmt {
			b.write_string('assert ')
			a.write_expr_scope_string(b, ts, s.data.es.expr)
			if s.data.es.message != c_nothing {
				b.write_string(', ')
				a.write_expr_scope_string(b, ts, s.data.es.message)
			}
		}
		.print_stmt {
			b.write_string(match s.data.print.print_kind {
				.println { 'println' }
				.print { 'print' }
				.eprintln { 'eprintln' }
				.eprint { 'eprint' }
			})
			b.write_string('(')
			a.write_expr_scope_string(b, ts, s.data.print.expr)
			b.write_string(')')
		}
		.block {
			if s.data.block.is_scoped {
				b.write_string('{ ')
			}
			for _, stmt_id in s.data.block.body {
				a.write_stmt_scope_string(b, ts, stmt_id)
			}
			if s.data.block.is_scoped {
				b.write_string(' }')
			}
		}
		.expr_stmt {
			a.write_expr_scope_string(b, ts, s.data.es.expr)
		}
		.decl {
			value := a.expr(s.data.decl.value)
			if value.kind == .fn_expr && !a.fn_data(value).is_anonymous {
				// `fn a() {}`
				a.write_expr_scope_string(b, ts, s.data.decl.value)
			} else {
				b.write_string(s.data.decl.ident)
				b.write_string(if s.data.decl.hints.has(.const) { ' :: ' } else { ' := ' })
				a.write_expr_scope_string(b, ts, s.data.decl.value)
			}
		}
		.for_stmt {
			a.write_for_scope_string(b, ts, s)
		}
		.break_stmt {
			b.write_string('break')
		}
		.continue_stmt {
			b.write_string('continue')
		}
		.return_stmt {
			// expr ExprId (0 = none)
			b.write_string('return TODO')
		}
		.struct_decl {
			b.write_string('TODO ')
			b.write_string(if a.struct_decl_data(s).is_union { w.c_keyword_union_ident } else { w.c_keyword_struct_ident })
			b.write_string(' ')
			b.write_string(a.struct_decl_data(s).ident)
		}
		.enum_decl {
			b.write_string('TODO EnumDeclStmt')
		}
		.alias_decl {
			b.write_string('alias ')
			b.write_string(s.data.alias_decl.ident)
			b.write_string(' = ')
			b.write_string(ts.ident(s.data.alias_decl.target_tid))
		}
		.semicolon {}
		.c_block {
			b.write_string('\$c ')
			b.write_string(s.data.cblock.lib)
			b.write_string(' { ')
			for i, line in s.data.cblock.lines {
				if i > 0 {
					b.write_string('; ')
				}
				b.write_string(line)
			}
			b.write_string(' }')
		}
		.comptime_stmt {
			b.write_string('\$')
			b.write_string(ct_ident_name(s.data.ct.ct_ident))
			b.write_string(' ')
			a.write_stmt_scope_string(b, ts, s.data.ct.stmt_body)
		}
		.import_stmt {
			b.write_string('\$import ')
			src := s.data.import.source_string(a.allocator)
			b.write_string(src)
			if s.data.import.is_file_path {
				a.allocator.free(src.str)
			}
			b.write_string(' as ')
			b.write_string(s.data.import.alias_name)
		}
		.context_push {
			b.write_string('push_context { ')
			a.write_stmt_scope_string(b, ts, s.data.defer.stmt_body)
			b.write_string(' }')
		}
		.defer_stmt {
			b.write_string(if s.data.defer.defer_fn_mode {
				'defer(fn) { '
			} else {
				'defer { '
			})
			a.write_stmt_scope_string(b, ts, s.data.defer.stmt_body)
			b.write_string(' }')
		}
		.mark {
			b.write_string('<')
			b.write_string(mark_kind_name(s.data.mark.mark_kind))
			b.write_string('>')
		}
	}
}

// write_for_scope_string writes the scope string of `for` statement `s` to `b`.
fn (a &Ast) write_for_scope_string(b &strings.Builder, ts &types.Types, s Stmt) {
	f := s.data.for
	match f.style {
		.for_in_range {
			b.write_string('for ')
			b.write_string(f.ident)
			b.write_string(' in ')
			a.write_expr_or_unknown(b, ts, f.cond)
			b.write_string('..')
			a.write_expr_or_unknown(b, ts, f.incr)
		}
		.for_in_array {
			b.write_string('for ')
			if f.key_ident != '' {
				b.write_string(f.key_ident)
				b.write_string(', ')
			}
			b.write_string(f.ident)
			b.write_string(' in ')
			a.write_expr_or_unknown(b, ts, f.cond)
		}
		.while {
			b.write_string('for')
			if f.cond != c_nothing {
				b.write_string(' ')
				a.write_expr_scope_string(b, ts, f.cond)
			}
			b.write_string(' { ')
			a.write_stmt_scope_string(b, ts, f.stmt_body)
			b.write_string(' }')
		}
		.for {
			b.write_string('for')
			if f.init != c_nothing {
				b.write_string(' ')
				a.write_stmt_scope_string(b, ts, f.init)
				b.write_string(';')
			}
			if f.cond != c_nothing {
				b.write_string(' ')
				a.write_expr_scope_string(b, ts, f.cond)
				b.write_string(';')
			}
			if f.incr != c_nothing {
				b.write_string(' ')
				a.write_expr_scope_string(b, ts, f.incr)
			}
			b.write_string(' { ')
			a.write_stmt_scope_string(b, ts, f.stmt_body)
			b.write_string(' }')
		}
	}
}

// write_expr_or_unknown writes the scope string of `id`, or `?` for no expression.
fn (a &Ast) write_expr_or_unknown(b &strings.Builder, ts &types.Types, id ExprId) {
	if id == c_nothing {
		b.write_string('?')
		return
	}
	a.write_expr_scope_string(b, ts, id)
}

// stmt_type_name returns the host's `type_name()` of a statement of kind `k` (e.g. `w.ast.DeclStmt`).
pub fn stmt_type_name(k StmtKind) string {
	return match k {
		.error_stmt { 'w.ast.ErrorStmt' }
		.assert_stmt { 'w.ast.AssertStmt' }
		.print_stmt { 'w.ast.PrintStmt' }
		.block { 'w.ast.BlockStmt' }
		.expr_stmt { 'w.ast.ExprStmt' }
		.decl { 'w.ast.DeclStmt' }
		.for_stmt { 'w.ast.ForStmt' }
		.break_stmt { 'w.ast.BreakStmt' }
		.continue_stmt { 'w.ast.ContinueStmt' }
		.return_stmt { 'w.ast.ReturnStmt' }
		.struct_decl { 'w.ast.UnionOrStructDeclStmt' }
		.enum_decl { 'w.ast.EnumDeclStmt' }
		.alias_decl { 'w.ast.AliasDeclStmt' }
		.semicolon { 'w.ast.SemicolonStmt' }
		.comptime_stmt { 'w.ast.CompTimeStmt' }
		.c_block { 'w.ast.CBlockStmt' }
		.import_stmt { 'w.ast.ImportStmt' }
		.context_push { 'w.ast.ContextPushStmt' }
		.defer_stmt { 'w.ast.DeferStmt' }
		.mark { 'w.ast.MarkStmt' }
	}
}

// `assert a == 0, 'a is zero'`
pub struct ExprStmtData {
	expr     ExprId // `a == 0`
	message  ExprId // `'a is zero'`, c_nothing = none
	scope_id string // assert_stmt
	src      string // assert_stmt: the source of `expr`
	fn_name  string // assert_stmt: the top level fn the `assert` is in
	report   AssertReport // assert_stmt
}

pub enum AssertReport {
	exit // `__assert_failed` report + end program
	test_return // `test.assert_fail` report + `test_` fn returns
	test_continue // `test.assert_fail` report + closure in a `test_` fn
	test_exit // `test.assert_fail_exit` report + end test program, *outside* a `test_` fn
}

pub enum PrintKind {
	println
	print
	eprintln
	eprint
}

// `print(ln)|eprint(ln)(<expr>)`
pub struct PrintData {
	print_kind PrintKind
	expr       ExprId
}

// { ... []StmtId }
pub struct BlockData {
	body      []StmtId
	is_scoped bool = true // == false: a collection of statements, useful for reuse
	scope_id  string // NOTE: Quirk: own anon scope when `is_scoped == true`, otherwise it's parent's!
}

// `x :: 1`, `x := 1`, `x :<type>= 1` or `x :<type>: 1` or `x :<type>: $foreign <lib> '<sym>'`.
pub struct DeclData {
	ident          string
	scope_id       string
	value          ExprId // w.c_nothing if `$foreign`.
	hints          w.Hints
	// `$foreign <lib> [<symbol>]`
	foreign_lib    string // the `<lib>` from `$foreign <lib>`
	foreign_symbol string // the `<symbol>` from `$foreign <lib> [<symbol>]`. empty when the W identifier is used as the symbol
	foreign_getter bool // `true` if declared as `$foreign <lib> fn '<getter>'` // TODO: a keeper? Nice for certain C interop (like errno) :/
	type_hint_tid  types.TypeId // `x :<type>: ...` annotation, if any
	is_pub         bool // `true` if declared `pub`
}

// `for (<stmt>); (<expr>); (<expr>) <{block stmt}>`
// `for <expr> <{block stmt}>`
// `for <ident> in <expr>..<expr> <{block stmt}>`
// `for <ident> in <expr> <{block stmt}>`
// `for <ident>, <ident> in <expr> <{block stmt}>`
pub struct ForData {
	init      StmtId // 0 = none
	prelude   []StmtId // for stmts that should be injected before `cond` (useful for "temp" variables)
	cond      ExprId // 0 = none; while, for_in_range: start expr; for_in_array: iterable expr
	incr      ExprId // 0 = none; for_in_range: end expr
	stmt_body StmtId
	style     LoopStyle
	ident     string // for_in_range, for_in_array: value variable name ('' otherwise)
	key_ident string // for_in_array: index variable name ('' for plain `for x in arr`)
	label     string // `<label>: for ...`, empty if none
}

// `break`
// `continue`
pub struct ScopeRefData {
	scope_id string
	label    string // `break <label>` / `continue <label>`, empty if none
}

// PolyParamDecl represents a *single* polymorphic parameter (in an `.<...>` list).
// `$T` (a type parameter) or `$N int`.
pub struct PolyParamDecl {
	ident      string // "T", "N"
	is_value   bool // `true` for `$N int` (compile-time value), `false` for `$T` (type)
	value_type types.TypeId // the declared type (e.g. `int`) if `is_value == true`
}

// `struct St { f1 int ... }` or `union U { f1 int ... }`
pub struct StructDeclData {
	ident         string
	scope_id      string
	is_union      bool
	is_pub        bool // `true` if declared `pub`
	// array is used to be able control/maintain the order
	struct_fields []StructField
	poly_params   []PolyParamDecl // `.<$N int, $T>` polymorphic parameters (empty = not a template)
	attributes    [4]Attribute
	hints         w.Hints = .const
}

// NOTE: port: the host's `UnionOrStructDeclStmt.type()` returns it by value, the port registers it in `ts`
pub fn struct_decl_type(ts &types.Types, sds &StructDeclData) types.TypeId {
	fields := []types.TypeField{cap: sds.struct_fields.len, @allocator: ts.allocator}
	for _, field in sds.struct_fields {
		fields << types.TypeField{
			ident:        field.ident
			tid:          field.tid
			default_expr: field.default_id
		}
	}
	return ts.add(types.TypeRec{
		kind: if sds.is_union { types.TypeKind.union_type } else { types.TypeKind.struct_type }
		data: types.TypeData{
			st: types.StructData{
				ident:      sds.ident
				scope_id:   sds.scope_id
				fields:     fields
				is_foreign: sds.attributes.has(w.c_attr_foreign)
			}
		}
	})
}

// `field <type> (@[attr])`
pub struct StructField {
	pos        w.Pos
	ident      string
	tid        types.TypeId
	default_id ExprId // 0 = no default
	attributes [4]Attribute // `@[...]` field attributes
}

// `enum Name [as <type>] { field [= expr] ... }`
pub struct EnumDeclData {
	ident       string
	scope_id    string
	as_prim     types.Prim = types.Prim.int // default .int; only integer primitives allowed
	is_pub      bool // `true` if declared `pub`
	enum_fields []EnumFieldDecl
	poly_params []PolyParamDecl // `.<$T>` polymorphic parameters (empty = not a template)
	attributes  [4]Attribute
	hints       w.Hints = .const
}

pub struct EnumFieldDecl {
	pos      w.Pos
	ident    string
	value_id ExprId // c_nothing = auto-increment
}

// `alias Name = <type>`
pub struct AliasDeclData {
	ident      string
	scope_id   string
	target_tid types.TypeId
	is_pub     bool // `true` if declared `pub`
	hints      w.Hints = .const // techincally an `alias` will *always* be a constant
}

// C backend information block: `$c <lib> { #include ...; $flag .c ...; $flag .ld ... }`
pub struct CBlockData {
	is_test bool // a `$test { ... }` block of a `_test.w` file, `lib` is empty
	lib     string
	lines   []string // e.g. ['#include <SDL.h>', '$flag .ld -lSDL3'] // TODO: a bit wild west at the moment, could be formal syntax??
}

// $<ident> <expr or stmt>
pub struct ComptimeStmtData {
	ct_ident  CompileTimeIdent
	stmt_body StmtId
	scope_id  string
}

// push_context { <body> }
// `defer { ... }` and `defer(fn) { ... }`
pub struct DeferData {
	defer_fn_mode bool
	stmt_body     StmtId
	uses_returned bool // `true` if `$returned` is used in `stmt_body`
}

// `$import <module path>|'<file path>' [as <alias>]`
pub struct ImportData {
	path          string // `.` separated module path
	is_file_path  bool // `true` for the `$import '<file path>' ...`
	alias_name    string // module name or if aliased, the alias
	is_referenced bool // `alias_name` is referenced in the same file
}

pub fn (d &ImportData) source_string(al mem.Allocator) string {
	return if d.is_file_path { "'${d.path}'"@(al) } else { d.path }
}

// `@[<ident>(: <expr>)]`
pub struct Attribute {
	ident string
	value ExprId = c_nothing
}

// has returns `true` if the attribute array contains `ident`.
pub fn (a [4]Attribute) has(ident string) bool {
	if ident == '' {
		panic('${@code.file}:${@code.line} has was passed an empty ident. This is highly likely a bug - no empty idents should ever be present')
	}
	for attribute in a {
		if attribute.ident == ident {
			return true
		}
	}
	return false
}

// get returns the attribute `ident`, or `none` if the array does not hold it.
pub fn (a [4]Attribute) get(ident string) ?Attribute {
	if ident == '' {
		panic('${@code.file}:${@code.line} get was passed an empty ident. This is highly likely a bug - no empty idents should ever be present')
	}
	for attribute in a {
		if attribute.ident == ident {
			return attribute
		}
	}
	return none
}

// collect_idents returns the non-empty attribute idents in slot order.
pub fn (a [4]Attribute) collect_idents(al mem.Allocator) []string {
	out := []string{cap: a.len, @allocator: al}
	for attribute in a {
		if attribute.ident != '' {
			out << attribute.ident
		}
	}
	return out
}

// is_empty returns `true` if the attribute array is empty.
@[inline]
pub fn (a [4]Attribute) is_empty() bool {
	return a[0].ident == ''
}

// clear clears the attribute array.
pub fn (a &[4]Attribute) clear() {
	for i in 0..a.len {
		a[i] = Attribute{}
	}
}

// value_expr returns value of declaration or expression statement `s`, or `c_nothing`.
pub fn (s &Stmt) value_expr() ExprId {
	return if s.kind == .decl { s.data.decl.value } else { s.data.es.expr }
}
