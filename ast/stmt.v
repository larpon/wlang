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

// | Comment

pub enum LoopStyle {
	for
	while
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
			for stmt in s.body {
				block += '${stmt.scope_string()}'
			}
			'${block}'
		}
		ExprStmt {
			'${s.expr.scope_string()}'
		}
		DeclStmt {
			op := if s.is_const { '::' } else { ':=' }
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
			// init ?Stmt
			// cond ?Expr
			// incr ?Expr
			// body Stmt
			'TODO ForStmt'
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
			'\$${s.ident} ${s.expr.scope_string()}'
		}
	}
}

pub struct ErrorStmt {
pub mut:
	pos   w.Pos
	value w.WError = w.WError{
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
	pos  w.Pos
	body []Stmt
}

pub struct ExprStmt {
pub mut:
	pos  w.Pos
	expr Expr
}

// `x := 1`
pub struct DeclStmt {
pub mut:
	pos      w.Pos
	ident    string
	scope_id string
	value    Expr
	is_const bool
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
pub struct ForStmt {
pub mut:
	pos   w.Pos
	init  ?Stmt
	cond  ?Expr
	incr  ?Expr
	body  Stmt
	style LoopStyle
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

// `return`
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
		ident: sf.ident
		type:  sf.type
	}
}

// TODO: remove
pub fn (sf &StructField) default_value() Expr {
	return match sf.type.w() {
		.int {
			IntegerLitExpr{
				value: '0'
			}
		}
		.string {
			StringExpr{
				value: ''
			}
		}
		.f64 {
			FloatLitExpr{
				value: '0.0'
			}
		}
		else {
			panic('${@FILE_LINE} TODO for field type ${sf.type.w()}')
		}
	}
}

pub struct SemicolonStmt {
pub mut:
	pos w.Pos
}

// $<ident> <expr>
pub struct CompTimeStmt {
pub mut:
	pos   w.Pos
	ident w.CompileTimeIdent
	expr  Expr
	// scope_id string
}
