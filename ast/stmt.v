// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

import w
import w.types

pub type Stmt = ErrorStmt
	| AssertStmt
	| PrintStmt
	| BlockStmt
	| ExprStmt
	| DeclStmt
	| ForStmt
	| BreakStmt
	| ContinueStmt
	| ReturnStmt
	| UnionOrStructDeclStmt
	| EnumDeclStmt
	| AliasDeclStmt
	| SemicolonStmt
	| CompTimeStmt
	| CBlockStmt
	| ImportStmt
	| ContextPushStmt
	| DeferStmt
	| MarkStmt // see `MarkKind`, e.g. `.deleted`

// | Comment

pub enum LoopStyle {
	for
	while
	for_in_range
	for_in_array
}

pub fn (s &Stmt) lookup_ident(a &AST, ident string, cfg LookupIdentConfig) ?Expr {
	match s {
		ErrorStmt {
			return none
		}
		AssertStmt {
			if found := a.expr(s.expr).lookup_ident(a, ident, cfg) {
				return found
			}
			if s.message == c_nothing {
				return none
			}
			return a.expr(s.message).lookup_ident(a, ident, cfg)
		}
		PrintStmt {
			return a.expr(s.expr).lookup_ident(a, ident, cfg)
		}
		BlockStmt {
			for stmt_id in s.body {
				if expr := a.stmt(stmt_id).lookup_ident(a, ident, cfg) {
					return expr
				}
			}
		}
		ExprStmt {
			return a.expr(s.expr).lookup_ident(a, ident, cfg)
		}
		DeclStmt {
			if !cfg.ignore_decls && s.ident == ident {
				return a.expr(s.value)
			}
			return a.expr(s.value).lookup_ident(a, ident, cfg)
		}
		ForStmt {
			if s.init != c_nothing {
				if res := a.stmt(s.init).lookup_ident(a, ident, cfg) {
					return res
				}
			}
			for sid in s.prelude {
				if res := a.stmt(sid).lookup_ident(a, ident, cfg) {
					return res
				}
			}
			if s.cond != c_nothing {
				if res := a.expr(s.cond).lookup_ident(a, ident, cfg) {
					return res
				}
			}
			if s.incr != c_nothing {
				if res := a.expr(s.incr).lookup_ident(a, ident, cfg) {
					return res
				}
			}
			return a.stmt(s.body).lookup_ident(a, ident, cfg)
		}
		BreakStmt, ContinueStmt {
			return none
		}
		ReturnStmt {
			if s.expr != c_nothing {
				return a.expr(s.expr).lookup_ident(a, ident, cfg)
			}
		}
		UnionOrStructDeclStmt {
			if s.ident == ident {
				return none
			}
		}
		EnumDeclStmt {
			if s.ident == ident {
				return none
			}
		}
		AliasDeclStmt {
			if s.ident == ident {
				return none
			}
		}
		SemicolonStmt {
			return none
		}
		CBlockStmt {
			return none
		}
		CompTimeStmt {
			return a.stmt(s.stmt).lookup_ident(a, ident, cfg)
		}
		ImportStmt {
			return none
		}
		ContextPushStmt {
			return a.stmt(s.body).lookup_ident(a, ident, cfg)
		}
		DeferStmt {
			return a.stmt(s.body).lookup_ident(a, ident, cfg)
		}
		MarkStmt {}
	}
	return none
}

pub fn (s Stmt) scope_string(a &AST) string {
	return match s {
		ErrorStmt {
			'(${s.value})'
		}
		AssertStmt {
			if s.message == c_nothing {
				'assert ${a.expr(s.expr).scope_string(a)}'
			} else {
				'assert ${a.expr(s.expr).scope_string(a)}, ${a.expr(s.message).scope_string(a)}'
			}
		}
		PrintStmt {
			'${s.kind}(${a.expr(s.expr).scope_string(a)})'
		}
		BlockStmt {
			mut block := ''
			if s.is_scoped {
				block += '{ '
			}
			for stmt_id in s.body {
				block += '${a.stmt(stmt_id).scope_string(a)}'
			}
			if s.is_scoped {
				block += ' }'
			}
			'${block}'
		}
		ExprStmt {
			'${a.expr(s.expr).scope_string(a)}'
		}
		DeclStmt {
			value := a.expr(s.value)
			if value is FnExpr && !value.is_anonymous {
				// `fn a() {}`
				a.expr(s.value).scope_string(a)
			} else {
				op := if s.hints.has(.const) { '::' } else { ':=' }
				'${s.ident} ${op} ${value.scope_string(a)}'
			}
		}
		ForStmt {
			match s.style {
				.for_in_range {
					cnd_str := if s.cond != c_nothing { a.expr(s.cond).scope_string(a) } else { '?' }
					inc_str := if s.incr != c_nothing { a.expr(s.incr).scope_string(a) } else { '?' }
					'for ${s.ident} in ${cnd_str}..${inc_str}'
				}
				.for_in_array {
					cnd_str := if s.cond != c_nothing { a.expr(s.cond).scope_string(a) } else { '?' }
					idents := if s.key_ident != '' { '${s.key_ident}, ${s.ident}' } else { s.ident }
					'for ${idents} in ${cnd_str}'
				}
				.while {
					mut cond := ''
					if s.cond != c_nothing {
						cond = ' ${a.expr(s.cond).scope_string(a)}'
					}
					'for${cond} { ${a.stmt(s.body).scope_string(a)} }'
				}
				.for {
					mut init := ''
					if s.init != c_nothing {
						init = ' ${a.stmt(s.init).scope_string(a)};'
					}
					mut cond := ''
					if s.cond != c_nothing {
						cond = ' ${a.expr(s.cond).scope_string(a)};'
					}
					mut incr := ''
					if s.incr != c_nothing {
						incr = ' ${a.expr(s.incr).scope_string(a)}'
					}
					'for${init}${cond}${incr} { ${a.stmt(s.body).scope_string(a)} }'
				}
			}
		}
		BreakStmt {
			'break'
		}
		ContinueStmt {
			'continue'
		}
		ReturnStmt {
			// expr ExprId (0 = none)
			'return TODO'
		}
		UnionOrStructDeclStmt {
			keyword := if s.is_union { w.c_keyword_union_ident } else { w.c_keyword_struct_ident }
			'TODO ${keyword} ${s.ident}'
		}
		EnumDeclStmt {
			'TODO EnumDeclStmt'
		}
		AliasDeclStmt {
			'alias ${s.ident} = ${s.target_type.ident()}'
		}
		SemicolonStmt {
			''
		}
		CBlockStmt {
			'\$c ${s.lib} { ${s.lines.join('; ')} }'
		}
		CompTimeStmt {
			'\$${s.ident} ${a.stmt(s.stmt).scope_string(a)}'
		}
		ImportStmt {
			'\$import ${s.source_string()} as ${s.alias}'
		}
		ContextPushStmt {
			'push_context { ${a.stmt(s.body).scope_string(a)} }'
		}
		DeferStmt {
			mode_suffix := if s.mode == .function { '(fn)' } else { '' }
			'defer${mode_suffix} { ${a.stmt(s.body).scope_string(a)} }'
		}
		MarkStmt {
			'<${s.kind}>'
		}
	}
}

pub struct ErrorStmt {
pub mut:
	pos   w.Pos
	value w.WError = w.WError{
		area: .ast
		text: 'undefined statement'
	}
}

// `assert a == 0, 'a is zero'`
pub struct AssertStmt {
pub:
	pos w.Pos
pub mut:
	expr     ExprId // `a == 0`
	message  ExprId // `'a is zero'`, c_nothing = none
	scope_id string
	src      string // the source of `expr`
	fn_name  string // the top level fn the `assert` is in
	report   AssertReport
}

pub enum AssertReport {
	exit          // `__assert_failed` report + end program
	test_return   // `test.assert_fail` report + `test_` fn returns
	test_continue // `test.assert_fail` report + closure in a `test_` fn
	test_exit     // `test.assert_fail_exit` report + end test program, *outside* a `test_` fn
}

pub enum PrintKind {
	println
	print
	eprintln
	eprint
}

// `print(ln)|eprint(ln)(<expr>)`
pub struct PrintStmt {
pub mut:
	pos  w.Pos
	kind PrintKind
	expr ExprId
}

// { ... []StmtId }
pub struct BlockStmt {
pub mut:
	pos       w.Pos
	body      []StmtId
	is_scoped bool = true // == false: a collection of statements, useful for reuse
	scope_id  string @[required] // NOTE: Quirk: own anon scope when `is_scoped == true`, otherwise it's parent's!
}

pub struct ExprStmt {
pub mut:
	pos  w.Pos
	expr ExprId
}

// `x :: 1`, `x := 1`, `x :<type>= 1` or `x :<type>: 1` or `x :<type>: $foreign <lib> '<sym>'`.
pub struct DeclStmt {
pub mut:
	pos       w.Pos
	ident     string
	scope_id  string @[required]
	value     ExprId // w.c_nothing if `$foreign`.
	hints     w.Hints = w.Hints.zero()
	foreign   OptForeign
	type_hint types.Type = types.c_type_unknown // `x :<type>: ...` annotation, if any
	is_pub    bool // `true` if declared `pub`
}

// `for (<stmt>); (<expr>); (<expr>) <{block stmt}>`
// `for <expr> <{block stmt}>`
// `for <ident> in <expr>..<expr> <{block stmt}>`
// `for <ident> in <expr> <{block stmt}>`
// `for <ident>, <ident> in <expr> <{block stmt}>`
pub struct ForStmt {
pub mut:
	pos       w.Pos
	init      StmtId   // 0 = none
	prelude   []StmtId // for stmts that should be injected before `cond` (useful for "temp" variables)
	cond      ExprId   // 0 = none; while, for_in_range: start expr; for_in_array: iterable expr
	incr      ExprId   // 0 = none; for_in_range: end expr
	body      StmtId
	style     LoopStyle
	ident     string // for_in_range, for_in_array: value variable name ('' otherwise)
	key_ident string // for_in_array: index variable name ('' for plain `for x in arr`)
	label     string // `<label>: for ...`, empty if none
}

// `break`
pub struct BreakStmt {
pub mut:
	pos      w.Pos
	scope_id string @[required]
	label    string // `break <label>`, empty if none
}

// `continue`
pub struct ContinueStmt {
pub mut:
	pos      w.Pos
	scope_id string @[required]
	label    string // `continue <label>`, empty if none
}

// `return (<expr>)`
pub struct ReturnStmt {
pub mut:
	pos  w.Pos
	expr ExprId // 0 = no return value
}

// PolyParamDecl represents a *single* polymorphic parameter (in an `.<...>` list).
// `$T` (a type parameter) or `$N int`.
pub struct PolyParamDecl {
pub mut:
	ident      string     // "T", "N"
	is_value   bool       // `true` for `$N int` (compile-time value), `false` for `$T` (type)
	value_type types.Type // the declared type (e.g. `int`) if `is_value == true`
}

// `struct St { f1 int ... }` or `union U { f1 int ... }`
pub struct UnionOrStructDeclStmt {
pub mut:
	pos      w.Pos
	ident    string
	scope_id string @[required]
	is_union bool
	is_pub   bool // `true` if declared `pub`
	// array is used to be able control/maintain the order
	fields      []StructField
	poly_params []PolyParamDecl // `.<$N int, $T>` polymorphic parameters (empty = not a template)
	attributes  [4]Attribute
	hints       w.Hints = .const
}

// is_polymorphic returns `true` if the declaration has `.<...>` type parameters.
pub fn (sds &UnionOrStructDeclStmt) is_polymorphic() bool {
	return sds.poly_params.len > 0
}

pub fn (sds &UnionOrStructDeclStmt) scope_id() string {
	return '${sds.scope_id}.${sds.ident}'
}

pub fn (sds &UnionOrStructDeclStmt) type() types.Type {
	mut fields := []types.Field{cap: sds.fields.len}
	for field in sds.fields {
		fields << field.type()
	}
	if sds.is_union {
		return types.Type(types.Union{
			ident:      sds.ident
			scope_id:   sds.scope_id
			is_foreign: sds.attributes.has(w.c_attr_foreign)
			fields:     fields
		})
	}
	return types.Type(types.Struct{
		ident:      sds.ident
		scope_id:   sds.scope_id
		is_foreign: sds.attributes.has(w.c_attr_foreign)
		fields:     fields
	})
}

pub fn (sds &UnionOrStructDeclStmt) get_field(ident string) !StructField {
	for field in sds.fields {
		if field.ident == ident {
			return field
		}
	}
	return error('(@FILE_LINE): field "${ident}" not found on UnionOrStructDeclStmt "${sds.ident}"')
}

// `field <type> (@[attr])`
pub struct StructField {
pub mut:
	pos        w.Pos
	ident      string
	type       types.Type
	default    ExprId       // 0 = no default
	attributes [4]Attribute // `@[...]` field attributes
}

pub fn (sf &StructField) type() types.Field {
	return types.Field{
		ident:        sf.ident
		type:         sf.type
		default_expr: u32(sf.default)
	}
}

pub fn (sf &StructField) default_value(mut a AST, origin_scope_id string) ExprId {
	return type_default_value_expr(mut a, sf.type, origin_scope_id)
}

// `enum Name [as <type>] { field [= expr] ... }`
pub struct EnumDeclStmt {
pub mut:
	pos         w.Pos
	ident       string
	scope_id    string @[required]
	as_type     w.Type = .int // default .int; only integer primitives allowed
	is_pub      bool // `true` if declared `pub`
	fields      []EnumField
	poly_params []PolyParamDecl // `.<$T>` polymorphic parameters (empty = not a template)
	attributes  [4]Attribute
	hints       w.Hints = .const
}

pub fn (eds &EnumDeclStmt) scope_id() string {
	return '${eds.scope_id}.${eds.ident}'
}

// is_polymorphic returns `true` if the declaration has `.<...>` type parameters.
pub fn (eds &EnumDeclStmt) is_polymorphic() bool {
	return eds.poly_params.len > 0
}

pub struct EnumField {
pub mut:
	pos   w.Pos
	ident string
	value ExprId // c_nothing = auto-increment
}

// `alias Name = <type>`
pub struct AliasDeclStmt {
pub mut:
	pos         w.Pos
	ident       string
	scope_id    string @[required]
	target_type types.Type
	is_pub      bool // `true` if declared `pub`
	hints       w.Hints = .const // techincally an `alias` will *always* be a constant
}

pub fn (ads &AliasDeclStmt) scope_id() string {
	return '${ads.scope_id}.${ads.ident}'
}

pub fn (ads &AliasDeclStmt) type() types.Type {
	return types.Type(types.Alias{
		ident:       ads.ident
		target_type: ads.target_type
	})
}

pub struct SemicolonStmt {
pub mut:
	pos w.Pos
}

// C backend information block: `$c <lib> { #include ...; $flag .c ...; $flag .ld ... }`
pub struct CBlockStmt {
pub mut:
	pos     w.Pos
	is_test bool // a `$test { ... }` block of a `_test.w` file, `lib` is empty
	lib     string
	lines   []string // e.g. ['#include <SDL.h>', '$flag .ld -lSDL3'] // TODO: a bit wild west at the moment, could be formal syntax??
}

// $<ident> <expr or stmt>
pub struct CompTimeStmt {
pub mut:
	pos      w.Pos
	ident    w.CompileTimeIdent
	stmt     StmtId
	scope_id string @[required]
}

// push_context { <body> }
pub struct ContextPushStmt {
pub:
	pos  w.Pos
	body StmtId
}

pub enum DeferMode {
	scoped   // `defer { ... }`
	function // `defer(fn) { ... }`
}

// `defer { ... }` and `defer(fn) { ... }`
pub struct DeferStmt {
pub:
	pos           w.Pos
	mode          DeferMode
	body          StmtId
	uses_returned bool // `true` if `$returned` is used in `body`
}

// `$import <module path>|'<file path>' [as <alias>]`
pub struct ImportStmt {
pub mut:
	pos           w.Pos
	path          string // `.` separated module path
	is_file_path  bool   // `true` for the `$import '<file path>' ...`
	alias         string // module name or if aliased, the alias
	is_referenced bool   // `alias` is referenced in the same file
}

pub fn (s &ImportStmt) source_string() string {
	return if s.is_file_path { "'${s.path}'" } else { s.path }
}

// `@[<ident>(: <expr>)]`
pub struct Attribute {
pub:
	ident string
	value ExprId = c_nothing
}

// has returns `true` if the attribute array contains `ident`.
pub fn (a [4]Attribute) has(ident string) bool {
	if ident == '' {
		panic('${@FILE_LINE} ${@FN} was passed an empty ident. This is highly likely a bug - no empty idents should ever be present')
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
		panic('${@FILE_LINE} ${@FN} was passed an empty ident. This is highly likely a bug - no empty idents should ever be present')
	}
	for attribute in a {
		if attribute.ident == ident {
			return attribute
		}
	}
	return none
}

// collect_idents returns attribute idents in slot order.
pub fn (a [4]Attribute) collect_idents() []string {
	mut out := []string{}
	for attribute in a {
		if attribute.ident != '' {
			out << attribute.ident
		}
	}
	return out
}

// is_empty returns `true` if the attribute array is empty.
pub fn (a [4]Attribute) is_empty() bool {
	return a[0].ident == ''
}

// clear clears the attribute array.
pub fn (mut a [4]Attribute) clear() {
	for i in 0 .. a.len {
		a[i] = Attribute{}
	}
}
