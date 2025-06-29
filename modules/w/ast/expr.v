module ast

import token

//
// Literal expressions
//

pub type Expr = NumberExpr | StringExpr | IdentExpr | BinaryExpr

pub struct NumberExpr {
pub mut:
	value f64
}

pub fn (e NumberExpr) expr() {}

pub struct StringExpr {
pub mut:
	value string
}

pub fn (e StringExpr) expr() {}

pub struct IdentExpr {
pub mut:
	value string
}

pub fn (e IdentExpr) expr() {}

//
// Complex expressions
//

// 10 + 5 * 2
pub struct BinaryExpr {
pub mut:
	left     Expr
	operator token.Token
	right    Expr
}

pub fn (e BinaryExpr) expr() {}
