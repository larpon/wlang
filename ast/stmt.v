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
	| SemicolonStmt
	| CompTimeStmt
	| ImportStmt

// | Comment

pub enum LoopStyle {
	for
	while
	for_in_range
}

pub fn (s &Stmt) lookup_ident(ident string) ?Expr {
	match s {
		ErrorStmt {
			return none
		}
		AssertStmt {
			return s.expr.lookup_ident(ident)
		}
		PrintStmt {
			return s.expr.lookup_ident(ident)
		}
		BlockStmt {
			for stmt in s.body {
				if expr := stmt.lookup_ident(ident) {
					return expr
				}
			}
		}
		ExprStmt {
			return s.expr.lookup_ident(ident)
		}
		DeclStmt {
			if s.ident == ident {
				return s.value
			}
			return s.value.lookup_ident(ident)
		}
		IfStmt {
			if res := s.cond.lookup_ident(ident) {
				return res
			}
			if res := s.body.lookup_ident(ident) {
				return res
			}
			for elif in s.elseif {
				if res := elif.cond.lookup_ident(ident) {
					return res
				}
				if res := elif.body.lookup_ident(ident) {
					return res
				}
			}
			if el := s.else {
				return el.lookup_ident(ident)
			}
		}
		ForStmt {
			if init := s.init {
				if res := init.lookup_ident(ident) {
					return res
				}
			}
			if cond := s.cond {
				if res := cond.lookup_ident(ident) {
					return res
				}
			}
			if incr := s.incr {
				if res := incr.lookup_ident(ident) {
					return res
				}
			}
			return s.body.lookup_ident(ident)
		}
		BreakStmt, ContinueStmt {
			return none
		}
		ReturnStmt {
			if expr := s.expr {
				return expr.lookup_ident(ident)
			}
		}
		StructDeclStmt {
			// Usually returns none unless you are looking for the struct name itself
			if s.ident == ident {
				// If you have a way to represent the struct as an Expr, return it here
				return none
			}
		}
		SemicolonStmt {
			return none
		}
		CompTimeStmt {
			return s.stmt.lookup_ident(ident)
		}
		ImportStmt {
			return none
		}
	}
	return none
}

pub fn (s Stmt) scope_string() string {
	return match s {
		ErrorStmt {
			'(${s.value})'
		}
		AssertStmt {
			'assert ${s.expr.scope_string()}'
		}
		PrintStmt {
			'println(${s.expr.scope_string()})'
		}
		BlockStmt {
			mut block := ''
			if s.is_scoped {
				block += '{ '
			}
			for stmt in s.body {
				block += '${stmt.scope_string()}'
			}
			if s.is_scoped {
				block += ' }'
			}
			'${block}'
		}
		ExprStmt {
			'${s.expr.scope_string()}'
		}
		DeclStmt {
			op := if s.hints.has(.const) { '::' } else { ':=' }
			'${s.ident} ${op} ${s.value.scope_string()}'
		}
		IfStmt {
			mut elifs := ''
			for elif in s.elseif {
				elifs += 'else if (elif.cond.scope_string() { ${elif.body.scope_string()} } '
			}
			mut els := ''
			if el := s.else {
				els = 'else { ${el.scope_string()} }'
			}
			'if (${s.cond.scope_string()}) { ${s.body.scope_string()} } ${elifs}${els}'
		}
		ForStmt {
			match s.style {
				.for_in_range {
					cnd_str := if cnd := s.cond { cnd.scope_string() } else { '?' }
					inc_str := if inc := s.incr { inc.scope_string() } else { '?' }
					'for ${s.ident} in ${cnd_str}..${inc_str}'
				}
				.while {
					mut cond := ''
					if cnd := s.cond {
						cond = ' ${cnd.scope_string()}'
					}
					'for${cond} { ${s.body.scope_string()} }'
				}
				.for {
					mut init := ''
					if nit := s.init {
						init = ' ${nit.scope_string()};'
					}
					mut cond := ''
					if cnd := s.cond {
						cond = ' ${cnd.scope_string()};'
					}
					mut incr := ''
					if inc := s.incr {
						incr = ' ${inc.scope_string()}'
					}
					'for${init}${cond}${incr} { ${s.body.scope_string()} }'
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
			// expr ?Expr
			'return TODO'
		}
		StructDeclStmt {
			'TODO StructDeclStmt'
		}
		SemicolonStmt {
			''
		}
		CompTimeStmt {
			'\$${s.ident} ${s.stmt.scope_string()}'
		}
		ImportStmt {
			'\$import ${s.source.scope_string()} as ${s.alias}'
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
	expr Expr // `a == 0`
	// extra Expr // `'a is zero'`
}

// `println(<expr>)`
pub struct PrintStmt {
pub mut:
	pos  w.Pos
	expr Expr
}

// { ... []Stmt }
pub struct BlockStmt {
pub mut:
	pos       w.Pos
	body      []Stmt
	is_scoped bool = true // == false; will act as a collection of statements, useful for reuse
}

pub struct ExprStmt {
pub mut:
	pos  w.Pos
	expr Expr
}

// `x :: 1`, `x := 1`, `x :<type>= 1` or `x :<type>: 1`
pub struct DeclStmt {
pub mut:
	pos      w.Pos
	ident    string
	scope_id string
	value    Expr
	hints    Hints = Hints.zero()
}

// `if <expr> { <stmt> }`
pub struct IfStmt {
pub mut:
	pos    w.Pos
	cond   Expr
	body   Stmt
	elseif []ElseIf
	else   ?Stmt
}

pub struct ElseIf {
pub:
	pos w.Pos
pub mut:
	cond Expr
	body Stmt
}

// `for (<stmt>); (<expr>); (<expr>) <{block stmt}>`
// `for <expr> <{block stmt}>`
// `for <ident> in <expr>..<expr> <{block stmt}>`
pub struct ForStmt {
pub mut:
	pos   w.Pos
	init  ?Stmt
	cond  ?Expr // while, for_in_range: start expr
	incr  ?Expr // for_in_range: end expr
	body  Stmt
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
	expr ?Expr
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
	default ?Expr // = <expr>
}

pub fn (sf &StructField) type() types.Field {
	return types.Field{
		ident:           sf.ident
		type:            sf.type
		default_literal: if d := sf.default { expr_literal_string(d) } else { none }
	}
}

pub fn (sf &StructField) default_value() Expr {
	return type_default_value_expr(sf.type)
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
	stmt  Stmt
	// scope_id string
}

// ImportStmt: $import source [as alias]
// source: IdentExpr (stdlib) or StringExpr (relative path)
// alias: always non-empty after parsing (defaults to module name for stdlib)
pub struct ImportStmt {
pub mut:
	pos    w.Pos
	source Expr
	alias  string
}
