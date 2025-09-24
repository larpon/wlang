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
	| InfixExpr
	| PrefixExpr
	| AssignExpr
	| CallExpr
	| MemberExpr
	| GroupExpr
	| FnExpr

// | Comment

// TODO: move to a checker step...
pub fn (e Expr) contains_ident(ident string) bool {
	return match e {
		IdentExpr {
			e.value == ident
		}
		ErrorExpr, BoolLitExpr, FloatLitExpr, IntegerLitExpr, StringExpr {
			false
		}
		InfixExpr {
			e.left.contains_ident(ident) || e.right.contains_ident(ident)
		}
		PrefixExpr {
			e.right.contains_ident(ident)
		}
		AssignExpr {
			e.left.contains_ident(ident) || e.right.contains_ident(ident)
		}
		CallExpr {
			e.callee.contains_ident(ident)
		}
		MemberExpr {
			e.left.contains_ident(ident)
		}
		GroupExpr {
			e.expr.contains_ident(ident)
		}
		FnExpr {
			false // TODO: ??
		}
		// Comment {
		// 	false
		// }
	}
}

// TODO: move to a checker step...
pub fn (e Expr) lookup_ident(ident string) ?Expr {
	match e {
		IdentExpr {
			if Expr(e).contains_ident(ident) {
				return e
			}
		}
		ErrorExpr, BoolLitExpr, FloatLitExpr, IntegerLitExpr, StringExpr {}
		InfixExpr {
			if e.left.contains_ident(ident) {
				return e.left.lookup_ident(ident)
			}
			if e.right.contains_ident(ident) {
				return e.right.lookup_ident(ident)
			}
		}
		PrefixExpr {
			return e.right.lookup_ident(ident)
		}
		AssignExpr {
			if e.left.contains_ident(ident) {
				return e.left.lookup_ident(ident)
			}
			if e.right.contains_ident(ident) {
				return e.right.lookup_ident(ident)
			}
		}
		CallExpr {
			return e.callee.lookup_ident(ident)
		}
		MemberExpr {
			return e.left.lookup_ident(ident)
		}
		GroupExpr {
			e.expr.lookup_ident(ident)
		}
		FnExpr {
			// none
		}
		// Comment {
		// 	// none
		// }
	}
	return none
}

pub fn (e Expr) scope_string() string {
	return match e {
		ErrorExpr {
			'(${e.value})'
		}
		BoolLitExpr {
			'${e.value}'
		}
		FloatLitExpr {
			'${e.value}'
		}
		IntegerLitExpr {
			if e.value.int() > 0 {
				'${e.value}'
			} else {
				'(${e.value})'
			}
		}
		IdentExpr {
			'${e.value}'
		}
		StringExpr {
			'${e.delim + e.value + e.delim}'
		}
		InfixExpr {
			'(${e.left.scope_string()} ${e.operator.lexeme} ${e.right.scope_string()})'
		}
		PrefixExpr {
			'(${e.operator.lexeme}${e.right.scope_string()})'
		}
		AssignExpr {
			'(${e.left.scope_string()} ${e.operator.lexeme} ${e.right.scope_string()})'
		}
		CallExpr {
			mut args := ''
			for arg in e.args {
				args += '(${arg.scope_string()})'
			}
			'(${e.callee.scope_string()}(${args}))'
		}
		MemberExpr {
			'(${e.left.scope_string()}.${e.ident})'
		}
		GroupExpr {
			'(${e.expr.scope_string()})'
		}
		FnExpr {
			'(TODO FnExpr)'
		}
	}
}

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
	delim string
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
pub struct InfixExpr {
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
	params   []FnParameter
	body     ?Stmt
	type     Type
}

pub fn (e FnExpr) to_stmt() Stmt {
	return FnDeclStmt{
		pos:      e.pos
		ident:    e.ident
		receiver: none // NOTE: function expressions can not be struct (receiver) methods
		captures: e.captures
		params:   e.params
		body:     e.body
		type:     e.type
	}
}

pub struct CallExpr {
pub:
	pos    w.Pos
	callee Expr
	end    w.Pos
	args   []Expr
}

// <left>.<ident>
pub struct MemberExpr {
pub:
	pos   w.Pos
	ident string
	left  Expr
}

pub struct GroupExpr {
pub:
	pos  w.Pos
	expr Expr
}
