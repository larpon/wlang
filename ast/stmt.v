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
			'\$${s.ident} ${s.stmt.scope_string()}'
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
		ident: sf.ident
		type:  sf.type
	}
}

// TODO: (re)move??
pub fn (sf &StructField) default_value() Expr {
	return match sf.type {
		types.Primitive {
			type := sf.type.type
			match type {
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
			panic('${@FILE_LINE} TODO for field type "${sf.type.type_name()}" ${sf.type.debug()}')
		}
	}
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
