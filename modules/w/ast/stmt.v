module ast

import w

pub type Stmt = ErrorStmt | PrintStmt | BlockStmt | ExprStmt | DeclStmt

pub struct ErrorStmt {
pub mut:
	value w.WError
}

// { ... []Stmt }
pub struct BlockStmt {
pub mut:
	body []Stmt
}

// pub fn (s BlockStmt) stmt() {}

pub struct ExprStmt {
pub mut:
	expr Expr
}

// pub fn (s ExprStmt) stmt() {}

pub struct DeclStmt {
pub mut:
	ident    string
	value    Expr
	type     Type
	is_const bool
}

pub struct PrintStmt {
pub mut:
	expr Expr
}
