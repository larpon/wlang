module ast

import w
import token

//
// Literal expressions
//

pub type Expr = ErrorExpr
	| FloatLitExpr
	| IntegerLitExpr
	| StringExpr
	| IdentExpr
	| BinaryExpr
	| PrefixExpr
	| AssignExpr

pub struct ErrorExpr {
pub mut:
	pos   w.Pos
	value w.WError
}

pub struct FloatLitExpr {
pub mut:
	pos   w.Pos
	value string
}

pub struct IntegerLitExpr {
pub mut:
	pos   w.Pos
	value string
}

pub struct StringExpr {
pub mut:
	pos   w.Pos
	value string
}

pub struct IdentExpr {
pub mut:
	pos   w.Pos
	value string
}

//
// Complex expressions
//

// 10 + 5 * 2
pub struct BinaryExpr {
pub mut:
	pos      w.Pos
	left     Expr
	operator token.Token
	right    Expr
}

// -/+<expr>
pub struct PrefixExpr {
pub mut:
	pos      w.Pos
	operator token.Token
	right    Expr
}

// `a = b + 5`, `a += c + 2` etc.
pub struct AssignExpr {
pub mut:
	pos      w.Pos
	left     Expr // assigned
	operator token.Token
	right    Expr
}
