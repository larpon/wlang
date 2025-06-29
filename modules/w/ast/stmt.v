module ast

// import token

pub type Stmt = BlockStmt | ExprStmt

// { ... []Stmt }
pub struct BlockStmt {
pub mut:
	body []Stmt
}

pub fn (s BlockStmt) stmt() {}

pub struct ExprStmt {
pub mut:
	expr Expr
}

pub fn (s ExprStmt) stmt() {}
