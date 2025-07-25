module ast

import w
import token

// pub const empty_expr = Expr(EmptyExpr(0))
// pub const empty_stmt = Stmt(EmptyStmt(0))
//
// type EmptyExpr = u8
// type EmptyStmt = u8

//
// Literal expressions
//

pub type Expr = ErrorExpr
	| BoolLitExpr
	| FloatLitExpr
	| IntegerLitExpr
	| StringExpr
	| IdentExpr
	| BinaryExpr
	| PrefixExpr
	| AssignExpr
	| CallExpr
	| FnExpr

pub struct ErrorExpr {
pub:
	pos   w.Pos
	value w.WError = w.WError{
		text: 'undefined expression'
	}
}

pub struct BoolLitExpr {
pub:
	pos   w.Pos
	value bool
}

pub struct FloatLitExpr {
pub:
	pos   w.Pos
	value string
}

pub struct IntegerLitExpr {
pub:
	pos   w.Pos
	value string
}

pub struct StringExpr {
pub:
	pos   w.Pos
	value string
}

pub struct IdentExpr {
pub:
	pos   w.Pos
	value string
}

//
// Complex expressions
//

// 10 + 5 * 2
pub struct BinaryExpr {
pub:
	pos      w.Pos
	left     Expr
	operator token.Token
	right    Expr
}

// -/+<expr>
pub struct PrefixExpr {
pub:
	pos      w.Pos
	operator token.Token
	right    Expr
}

// `a = b + 5`, `a += c + 2` etc.
pub struct AssignExpr {
pub:
	pos      w.Pos
	left     Expr // assigned
	operator token.Token
	right    Expr
}

pub struct FnExpr {
pub:
	pos      w.Pos
	ident    string
	captures []string
	params   []Parameter
	body     ?Stmt
	type     w.Type
}

pub fn (e FnExpr) to_stmt() Stmt {
	return FnDeclStmt{
		pos:      e.pos
		ident:    e.ident
		captures: e.captures
		params:   e.params
		body:     e.body
		type:     e.type
	}
}

pub struct CallExpr {
pub:
	pos    w.Pos
	caller Expr
	end    w.Pos
	args   []Expr
}
