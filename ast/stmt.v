module ast

import w

pub type Stmt = ErrorStmt | AssertStmt | PrintStmt | BlockStmt | ExprStmt | DeclStmt

pub struct ErrorStmt {
pub mut:
	pos   w.Pos
	value w.WError
}

// { ... []Stmt }
pub struct BlockStmt {
pub mut:
	pos  w.Pos
	body []Stmt
}

// pub fn (s BlockStmt) stmt() {}

pub struct ExprStmt {
pub mut:
	pos  w.Pos
	expr Expr
}

// pub fn (s ExprStmt) stmt() {}

// `x := 1`
pub struct DeclStmt {
pub mut:
	pos      w.Pos
	ident    string
	value    Expr
	type     Type
	is_const bool
}

// `println(<expr>)`
pub struct PrintStmt {
pub mut:
	pos  w.Pos
	expr Expr
}

// `assert a == 0, 'a is zero'`
pub struct AssertStmt {
pub:
	pos w.Pos
pub mut:
	expr  Expr // `a == 0`
	extra Expr // `'a is zero'`
}
