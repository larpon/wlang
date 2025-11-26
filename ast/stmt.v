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
	pos   w.Pos
	ident string
	scope string
	// arrays are used to be able control/maintain the order
	fields  []StructField
	methods []FnExpr
}

pub fn (sds &StructDeclStmt) scope_key() string {
	return '${sds.scope}.${sds.ident}'
}

pub fn (sds &StructDeclStmt) type() types.Struct {
	mut fields := []types.Field{cap: sds.fields.len}
	for field in sds.fields {
		fields << field.type()
	}
	mut methods := []types.Method{cap: sds.methods.len}
	for method in sds.methods {
		methods << types.Method{
			ident: method.ident
			type:  method.type()
		}
	}
	st := types.Struct{
		ident:   sds.ident
		fields:  fields
		methods: methods
	}
	return st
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

pub struct Receiver {
pub mut:
	pos   w.Pos
	name  string
	ident string
}

pub struct SemicolonStmt {
pub mut:
	pos w.Pos
}

pub fn (s Stmt) used_call_expr() []CallExpr {
	mut call_exprs := []CallExpr{}
	match s {
		ErrorStmt, BreakStmt, ContinueStmt, SemicolonStmt {}
		AssertStmt {
			call_exprs << s.expr.used_call_expr()
		}
		PrintStmt {
			call_exprs << s.expr.used_call_expr()
		}
		BlockStmt {
			for stmt in s.body {
				call_exprs << stmt.used_call_expr()
			}
		}
		ExprStmt {
			call_exprs << s.expr.used_call_expr()
		}
		DeclStmt {
			call_exprs << s.value.used_call_expr()
		}
		IfStmt {
			call_exprs << s.cond.used_call_expr()
			call_exprs << s.body.used_call_expr()
			for elif in s.elseif {
				call_exprs << elif.body.used_call_expr()
			}
			if el := s.else {
				call_exprs << el.used_call_expr()
			}
		}
		ForStmt {
			if init := s.init {
				call_exprs << init.used_call_expr()
			}
			if cond := s.cond {
				call_exprs << cond.used_call_expr()
			}
			if incr := s.incr {
				call_exprs << incr.used_call_expr()
			}
			call_exprs << s.body.used_call_expr()
		}
		ReturnStmt {
			if expr := s.expr {
				call_exprs << expr.used_call_expr()
			}
		}
		StructDeclStmt {
			// TODO:: StructDeclStmt
		}
	}
	return call_exprs
}
