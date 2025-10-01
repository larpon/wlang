module ast

import w
import token

// pub const empty_expr = Expr(EmptyExpr(0))
// pub const empty_stmt = Stmt(EmptyStmt(0))
//
// type EmptyExpr = u8
// type EmptyStmt = u8

pub type Expr = ErrorExpr
	| BoolLitExpr // true false
	| FloatLitExpr // 1.1
	| IntegerLitExpr // 1
	| StringExpr // "hello" 'world'
	| ArrayInitExpr // [?<<expr>,>]?<type>{<init expr>}
	| MapInitExpr // #[<key expr>]<value expr>{<init expr>} or #{<<key expr>: <value expr>>,}
	| IdentExpr // my_var
	| InfixExpr // <left><operator><right>
	| PrefixExpr // <operator><right>
	| AssignExpr // <left> = <right>
	| CallExpr // <expr>()
	| IndexExpr // <left>[<expr>]
	| MemberExpr // <left>.<ident>
	| GroupExpr // (<expr>)
	| FnExpr // fn<?ident>(<args>) <type> ?<{body}>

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
		IndexExpr {
			e.left.contains_ident(ident) || e.index.contains_ident(ident)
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
		ArrayInitExpr {
			mut exprs_has := false
			for exprr in e.exprs {
				if exprr.contains_ident(ident) {
					exprs_has = true
					break
				}
			}

			mut init_has := false
			if init := e.init {
				init_has = init.contains_ident(ident)
			}
			mut cap_has := false
			if cap := e.cap {
				cap_has = cap.contains_ident(ident)
			}

			exprs_has || init_has || cap_has || e.len.contains_ident(ident)
		}
		MapInitExpr {
			mut exprs_has := false
			for kv_pair in e.kv_exprs {
				if kv_pair.key.contains_ident(ident) {
					exprs_has = true
					break
				} else if kv_pair.value.contains_ident(ident) {
					exprs_has = true
					break
				}
			}
			mut init_has := false
			if init := e.init {
				init_has = init.contains_ident(ident)
			}
			mut cap_has := false
			if cap := e.cap {
				cap_has = cap.contains_ident(ident)
			}

			exprs_has || init_has || cap_has || e.len.contains_ident(ident)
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
			return e.right.lookup_ident(ident)
		}
		PrefixExpr {
			return e.right.lookup_ident(ident)
		}
		AssignExpr {
			if e.left.contains_ident(ident) {
				return e.left.lookup_ident(ident)
			}
			return e.right.lookup_ident(ident)
		}
		CallExpr {
			return e.callee.lookup_ident(ident)
		}
		IndexExpr {
			if e.left.contains_ident(ident) {
				return e.left.lookup_ident(ident)
			}
			return e.index.lookup_ident(ident)
		}
		MemberExpr {
			return e.left.lookup_ident(ident)
		}
		GroupExpr {
			e.expr.lookup_ident(ident)
		}
		FnExpr {
			// TODO: none
		}
		ArrayInitExpr {
			// TODO: none
		}
		MapInitExpr {
			// TODO: none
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
			'${e.value}'
		}
		StringExpr {
			'${e.delim + e.value + e.delim}'
		}
		ArrayInitExpr {
			mut exprs := ''
			for expr in e.exprs {
				exprs += '${expr.scope_string()}, '
			}
			exprs = exprs.trim_right(', ')
			'([${exprs}])'
		}
		MapInitExpr {
			mut exprs := ''
			for kv_pair in e.kv_exprs {
				exprs += '${kv_pair.key.scope_string()}: ${kv_pair.value.scope_string()}, '
			}
			exprs = exprs.trim_right(', ')
			'(#{${exprs}})'
		}
		IdentExpr {
			'${e.value}'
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
		IndexExpr {
			'(${e.left.scope_string()}[${e.index.scope_string()}])'
		}
		MemberExpr {
			'(${e.left.scope_string()}.${e.ident})'
		}
		GroupExpr {
			'(${e.expr.scope_string()})'
		}
		FnExpr {
			// TODO: implement this
			'TODO: scope_string for ${e}'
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

// [<stuff...>]
pub struct ArrayInitExpr {
pub:
	pos   w.Pos
	type  Type
	exprs []Expr
	init  ?Expr
	cap   ?Expr
	len   Expr
}

// #[<stuff...>] or #{<stuff...>}
pub struct MapInitExpr {
pub:
	pos        w.Pos
	key_type   Type
	value_type Type
	kv_exprs   []MapKeyValuePair
	init       ?Expr
	cap        ?Expr
	len        Expr
}

pub struct MapKeyValuePair {
pub:
	key   Expr
	value Expr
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

// <-/!><expr>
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

// fn<ident>?([<captures>])(<params>) ?<type> ?<{<body>}>
pub struct FnExpr {
pub:
	pos         w.Pos
	ident       string
	captures    []string
	params      []FnParameter
	body        ?Stmt
	return_type Type
}

// to_stmt returns the `FnExpr` as a `Stmt(FnDeclStmt)`
pub fn (e FnExpr) to_stmt() Stmt {
	return FnDeclStmt{
		pos:         e.pos
		ident:       e.ident
		receiver:    none // NOTE: function expressions can not be struct (receiver) methods
		captures:    e.captures
		params:      e.params
		body:        e.body
		return_type: e.return_type
	}
}

// <callee>(<args>)
pub struct CallExpr {
pub:
	pos    w.Pos
	callee Expr
	end    w.Pos
	args   []Expr
}

// <left>[<index>]
pub struct IndexExpr {
pub:
	pos   w.Pos
	left  Expr
	index Expr
}

// <left>.<ident>
pub struct MemberExpr {
pub:
	pos   w.Pos
	left  Expr
	ident string
}

// (<expr)
pub struct GroupExpr {
pub:
	pos  w.Pos
	expr Expr
}
