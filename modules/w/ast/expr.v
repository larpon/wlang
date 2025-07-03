module ast

import w
import token

//
// Literal expressions
//

pub type Expr = ErrorExpr
	| FloatLiteral
	| IntegerLiteral
	| StringExpr
	| IdentExpr
	| BinaryExpr
	| PrefixExpr
	| AssignExpr

pub struct ErrorExpr {
pub mut:
	value w.WError
}

// pub fn (e ErrorExpr) expr() {}

pub struct FloatLiteral {
pub mut:
	value string
}

pub struct IntegerLiteral {
pub mut:
	value string
}

// pub fn (e FloatExpr) expr() {}

pub struct StringExpr {
pub mut:
	value string
}

// pub fn (e StringExpr) expr() {}

pub struct IdentExpr {
pub mut:
	value string
}

// pub fn (e IdentExpr) expr() {}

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

// pub fn (e BinaryExpr) expr() {}

// -/+<expr>
pub struct PrefixExpr {
pub mut:
	operator token.Token
	right    Expr
}

// pub fn (e PrefixExpr) expr() {}

// `a = b + 5`, `a += c + 2` etc.
pub struct AssignExpr {
pub mut:
	left     Expr // assigned
	operator token.Token
	right    Expr
}

// pub fn (e AssignExpr) expr() {}
