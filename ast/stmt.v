module ast

import w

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
	| FnDeclStmt
	| StructDeclStmt
	| SemicolonStmt

// | Comment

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
	type     Type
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
	pos  w.Pos
	init ?Stmt
	cond ?Expr
	incr ?Expr
	body Stmt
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

pub struct FnParameter {
pub mut:
	pos   w.Pos
	ident string
	type  Type
	// is_mut bool
}

// fn <ident>(<FnParameter>,?) <type> <block stmt>
pub struct FnDeclStmt {
pub mut:
	pos      w.Pos
	ident    string
	receiver ?Receiver
	captures []string
	params   []FnParameter
	body     ?Stmt
	type     Type
}

pub fn (s FnDeclStmt) to_expr() Expr {
	return FnExpr{
		pos:   s.pos
		ident: s.ident
		// receiver: s.receiver // NOTE: function expressions can not be struct (receiver) methods
		captures: s.captures
		params:   s.params
		body:     s.body
		type:     s.type
	}
}

// `struct St { f1 int ... }`
pub struct StructDeclStmt {
pub mut:
	pos    w.Pos
	ident  string
	fields []StructField
}

// `field <type>`
pub struct StructField {
pub mut:
	pos   w.Pos
	ident string
	type  Type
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
