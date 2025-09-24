module parser

import w
import ast
import token

pub fn (mut p Parser) fn_type(bp token.Precedence) !ast.FnType {
	// Prefix/NUD
	p.expect(.lpar) or {
		return error('(${@FILE_LINE}) failed parsing function type: ${err.msg()}')
	}
	mut parameters := []ast.Type{}
	for p.cur().kind != .rpar {
		if p.peek(1).kind == .ident {
			p.match(.ident) // Ignore identifiers
		}

		type := p.any_type(.lowest)
		parameters << type
		// TODO: limit amount of arguments!?
		if p.match(.comma) {
			continue
		}
		break
	}

	p.expect(.rpar) or {
		return error('(${@FILE_LINE}) could not parse end of function type expression ${err.msg()}')
	}

	mut return_type := ast.Type(ast.Type.primitive(.void))
	if p.cur().kind in [.ident, .key_fn] {
		return_type = p.any_type(.lowest)
	}

	return ast.FnType{
		params: parameters
		ret:    return_type
	}
}

pub fn (mut p Parser) any_type(bp token.Precedence) ast.Type {
	// return any_type(mut p, bp)

	pos := p.cur().pos()
	// If the type is a function
	if p.match(.key_fn) {
		return p.fn_type(bp) or { return p.error_type('(${@FILE_LINE}) ${err.msg()}', pos: pos) }
	}
	// Prefix/NUD
	primitive_type := p.cur()
	p.expect(.ident) or {
		return p.error_type('(${@FILE_LINE}) could not parse primitive type: ${err.msg()}',
			pos: pos
		)
	}
	type := w.Type.from(primitive_type.lexeme) or {
		// NOTE: user types
		return p.user_types[primitive_type.lexeme] or {
			return p.error_type('(${@FILE_LINE}) primitive type conversion of "${primitive_type.lexeme}" failed: ${err.msg()}',
				pos: pos
			)
		}
	}

	return ast.PrimitiveType{
		type: type
	}
}

pub fn (mut p Parser) register_user_type(ident string, w_type w.Type) {
	p.user_types[ident] = ast.Type.primitive(w_type)
}

pub fn (mut p Parser) type_from_expr(expr ast.Expr) ast.Type {
	// dump(expr)
	return match expr {
		ast.ErrorExpr {
			ast.ErrorType{
				type:  .unknown
				value: expr.value
			}
		}
		ast.BoolLitExpr {
			ast.Type.primitive(.bool)
		}
		ast.IntegerLitExpr {
			ast.Type.primitive(.int)
		}
		ast.FloatLitExpr {
			ast.Type.primitive(.f64)
		}
		ast.StringExpr {
			ast.Type.primitive(.string)
		}
		ast.ArrayInitExpr {
			expr.type
		}
		ast.IdentExpr {
			if expr.value.starts_with_capital() {
				ast.Type.primitive(.struct)
			} else {
				p.user_types[expr.value] or { return ast.Type.primitive(.unknown) } // TODO: faster and better solution!?
			}
		}
		ast.InfixExpr {
			// <left> +/-/>/< <right>
			mut typ := w.Type.i8
			if expr.operator.kind in [.and, .or, .not, .boolean_or_assign, .boolean_and_assign,
				.eq, .ne, .gt, .lt, .ge, .le] {
				typ = .bool
			} else {
				typ = p.type_from_expr(expr.left).type
			}
			ast.Type.primitive(typ)
		}
		ast.PrefixExpr {
			// !/+/-<right>
			mut typ := w.Type.i8
			if expr.operator.kind == .not {
				typ = .bool
			} else {
				typ = p.type_from_expr(expr.right).type
			}
			ast.Type.primitive(typ)
		}
		ast.AssignExpr {
			// <left> = <right>
			typ := p.type_from_expr(expr.right).type
			ast.Type.primitive(typ)
		}
		ast.CallExpr {
			p.type_from_expr(expr.callee) // TODO: figure out/check if this is correct
		}
		ast.MemberExpr {
			// <left>.<ident>
			typ := p.type_from_expr(expr.left).type // TODO: figure out/check if this is correct
			ast.Type.primitive(typ)
		}
		ast.GroupExpr {
			// (<expr>)
			typ := p.type_from_expr(expr.expr).type // TODO: figure out/check if this is correct
			ast.Type.primitive(typ)
		}
		ast.FnExpr {
			expr.type // return type
		}
		// ast.Comment {
		// 	ast.Type.primitive(.comment)
		// }
	}
}
