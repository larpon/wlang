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
	| IfStmt
	| ForStmt
	| BreakStmt
	| ContinueStmt
	| ReturnStmt
	| StructDeclStmt
	| EnumDeclStmt
	| SemicolonStmt
	| CompTimeStmt
	| ImportStmt
	| ContextPushStmt

// | Comment

pub enum LoopStyle {
	for
	while
	for_in_range
}

pub fn (s &Stmt) lookup_ident(a &AST, ident string) ?Expr {
	match s {
		ErrorStmt {
			return none
		}
		AssertStmt {
			return a.expr(s.expr).lookup_ident(a, ident)
		}
		PrintStmt {
			return a.expr(s.expr).lookup_ident(a, ident)
		}
		BlockStmt {
			for stmt_id in s.body {
				if expr := a.stmt(stmt_id).lookup_ident(a, ident) {
					return expr
				}
			}
		}
		ExprStmt {
			return a.expr(s.expr).lookup_ident(a, ident)
		}
		DeclStmt {
			if s.ident == ident {
				return a.expr(s.value)
			}
			return a.expr(s.value).lookup_ident(a, ident)
		}
		IfStmt {
			if res := a.expr(s.cond).lookup_ident(a, ident) {
				return res
			}
			if res := a.stmt(s.body).lookup_ident(a, ident) {
				return res
			}
			for elif in s.elseif {
				if res := a.expr(elif.cond).lookup_ident(a, ident) {
					return res
				}
				if res := a.stmt(elif.body).lookup_ident(a, ident) {
					return res
				}
			}
			if s.else != c_nothing {
				return a.stmt(s.else).lookup_ident(a, ident)
			}
		}
		ForStmt {
			if s.init != c_nothing {
				if res := a.stmt(s.init).lookup_ident(a, ident) {
					return res
				}
			}
			if s.cond != c_nothing {
				if res := a.expr(s.cond).lookup_ident(a, ident) {
					return res
				}
			}
			if s.incr != c_nothing {
				if res := a.expr(s.incr).lookup_ident(a, ident) {
					return res
				}
			}
			return a.stmt(s.body).lookup_ident(a, ident)
		}
		BreakStmt, ContinueStmt {
			return none
		}
		ReturnStmt {
			if s.expr != c_nothing {
				return a.expr(s.expr).lookup_ident(a, ident)
			}
		}
		StructDeclStmt {
			if s.ident == ident {
				return none
			}
		}
		EnumDeclStmt {
			if s.ident == ident {
				return none
			}
		}
		SemicolonStmt {
			return none
		}
		CompTimeStmt {
			return a.stmt(s.stmt).lookup_ident(a, ident)
		}
		ImportStmt {
			return none
		}
		ContextPushStmt {
			return a.stmt(s.body).lookup_ident(a, ident)
		}
	}
	return none
}

pub fn (s Stmt) scope_string(a &AST) string {
	return match s {
		ErrorStmt {
			'(${s.value})'
		}
		AssertStmt {
			'assert ${a.expr(s.expr).scope_string(a)}'
		}
		PrintStmt {
			'println(${a.expr(s.expr).scope_string(a)})'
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
			op := if s.hints.has(.const) { '::' } else { ':=' }
			'${s.ident} ${op} ${a.expr(s.value).scope_string(a)}'
		}
		IfStmt {
			if s.is_match() {
				mut cases := '${a.expr(s.cond).scope_string(a)} { ${a.stmt(s.body).scope_string(a)} } '
				for elif in s.elseif {
					cases += '${a.expr(elif.cond).scope_string(a)} { ${a.stmt(elif.body).scope_string(a)} } '
				}
				mut els := ''
				if s.else != c_nothing {
					els = 'else { ${a.stmt(s.else).scope_string(a)} }'
				}
				'match (${a.expr(s.match_expr).scope_string(a)}) { ${cases}${els}}'
			} else {
				mut elifs := ''
				for elif in s.elseif {
					elifs += 'else if (${a.expr(elif.cond).scope_string(a)}) { ${a.stmt(elif.body).scope_string(a)} } '
				}
				mut els := ''
				if s.else != c_nothing {
					els = 'else { ${a.stmt(s.else).scope_string(a)} }'
				}
				'if (${a.expr(s.cond).scope_string(a)}) { ${a.stmt(s.body).scope_string(a)} } ${elifs}${els}'
			}
		}
		ForStmt {
			match s.style {
				.for_in_range {
					cnd_str := if s.cond != c_nothing { a.expr(s.cond).scope_string(a) } else { '?' }
					inc_str := if s.incr != c_nothing { a.expr(s.incr).scope_string(a) } else { '?' }
					'for ${s.ident} in ${cnd_str}..${inc_str}'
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
		StructDeclStmt {
			'TODO StructDeclStmt'
		}
		EnumDeclStmt {
			'TODO EnumDeclStmt'
		}
		SemicolonStmt {
			''
		}
		CompTimeStmt {
			'\$${s.ident} ${a.stmt(s.stmt).scope_string(a)}'
		}
		ImportStmt {
			'\$import ${a.expr(s.source).scope_string(a)} as ${s.alias}'
		}
		ContextPushStmt {
			'push_context { ${a.stmt(s.body).scope_string(a)} }'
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
	expr ExprId // `a == 0`
	// extra ExprId // `'a is zero'`
}

// `println(<expr>)`
pub struct PrintStmt {
pub mut:
	pos  w.Pos
	expr ExprId
}

// { ... []StmtId }
pub struct BlockStmt {
pub mut:
	pos       w.Pos
	body      []StmtId
	is_scoped bool = true // == false; will act as a collection of statements, useful for reuse
}

pub struct ExprStmt {
pub mut:
	pos  w.Pos
	expr ExprId
}

// `x :: 1`, `x := 1`, `x :<type>= 1` or `x :<type>: 1`
pub struct DeclStmt {
pub mut:
	pos      w.Pos
	ident    string
	scope_id string
	value    ExprId
	hints    Hints = Hints.zero()
}

// `if <expr> { <stmt> }`
// `match <expr> { <case_val> { <stmt> } ... [else { <stmt> }] }`
pub struct IfStmt {
pub mut:
	pos        w.Pos
	match_expr ExprId // original match subject; c_nothing for regular if
	cond       ExprId
	body       StmtId
	elseif     []ElseIf
	else       StmtId // 0 = no else
}

pub fn (s IfStmt) is_match() bool {
	return s.match_expr != c_nothing
}

pub struct ElseIf {
pub:
	pos w.Pos
pub mut:
	cond ExprId
	body StmtId
}

// `for (<stmt>); (<expr>); (<expr>) <{block stmt}>`
// `for <expr> <{block stmt}>`
// `for <ident> in <expr>..<expr> <{block stmt}>`
pub struct ForStmt {
pub mut:
	pos   w.Pos
	init  StmtId // 0 = none
	cond  ExprId // 0 = none; while, for_in_range: start expr
	incr  ExprId // 0 = none; for_in_range: end expr
	body  StmtId
	style LoopStyle
	ident string // for_in_range: loop variable name ('' otherwise)
}

// `break`
pub struct BreakStmt {
pub mut:
	pos w.Pos
}

// `continue`
pub struct ContinueStmt {
pub mut:
	pos w.Pos
}

// `return (<expr>)`
pub struct ReturnStmt {
pub mut:
	pos  w.Pos
	expr ExprId // 0 = no return value
}

// `struct St { f1 int ... }`
pub struct StructDeclStmt {
pub mut:
	pos      w.Pos
	ident    string
	scope_id string
	// array is used to be able control/maintain the order
	fields []StructField
	hints  Hints = .const
}

pub fn (sds &StructDeclStmt) scope_id() string {
	return '${sds.scope_id}.${sds.ident}'
}

pub fn (sds &StructDeclStmt) type() types.Struct {
	mut fields := []types.Field{cap: sds.fields.len}
	for field in sds.fields {
		fields << field.type()
	}
	st := types.Struct{
		ident:  sds.ident
		fields: fields
	}
	return st
}

pub fn (sds &StructDeclStmt) get_field(ident string) !StructField {
	for field in sds.fields {
		if field.ident == ident {
			return field
		}
	}
	return error('(@FILE_LINE): field "${ident}" not found on StructDeclStmt "${sds.ident}"')
}

// `field <type>`
pub struct StructField {
pub mut:
	pos     w.Pos
	ident   string
	type    types.Type
	default ExprId // 0 = no default
}

pub fn (sf &StructField) type() types.Field {
	return types.Field{
		ident:           sf.ident
		type:            sf.type
		default_literal: if sf.default != c_nothing {
			// Need an AST to resolve, but this method doesn't have one.
			// TODO: rework this to pass AST when needed
			none
		} else {
			none
		}
	}
}

pub fn (sf &StructField) default_value(mut a AST) ExprId {
	return type_default_value_expr(mut a, sf.type)
}

// `enum Name [as <type>] { field [= expr] ... }`
pub struct EnumDeclStmt {
pub mut:
	pos      w.Pos
	ident    string
	scope_id string
	as_type  w.Type = .int // default .int; only integer primitives allowed
	fields   []EnumField
	hints    Hints = .const
}

pub fn (eds &EnumDeclStmt) scope_id() string {
	return '${eds.scope_id}.${eds.ident}'
}

pub struct EnumField {
pub mut:
	pos   w.Pos
	ident string
	value ExprId // c_nothing = auto-increment
}

pub struct SemicolonStmt {
pub mut:
	pos w.Pos
}

// $<ident> <expr or stmt>
pub struct CompTimeStmt {
pub mut:
	pos   w.Pos
	ident w.CompileTimeIdent
	stmt  StmtId
	// scope_id string
}

// push_context { <body> }
pub struct ContextPushStmt {
pub:
	pos  w.Pos
	body StmtId
}

// $import source [as alias]
// source: IdentExpr (stdlib) or StringExpr (relative path)
// alias: always non-empty after parsing (defaults to module name for stdlib)
pub struct ImportStmt {
pub mut:
	pos    w.Pos
	source ExprId
	alias  string
}
