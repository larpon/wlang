module parser

import w
import ast

pub fn (mut p Parser) fn_type(bp BindingPower) !ast.FnType {
	// NUD
	p.expect(.lpar) or {
		return error('(${@FILE_LINE}) failed parsing function type: ${err.msg()}')
	}
	mut parameters := []ast.Type{}
	for p.cur().kind != .rpar {
		if p.peek(1).kind == .ident {
			p.match(.ident) // Ignore identifiers
		}

		type := p.any_type(.default)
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
		return_type = p.any_type(.default)
	}

	return ast.FnType{
		params: parameters
		ret:    return_type
	}
}

pub fn (mut p Parser) any_type(bp BindingPower) ast.Type {
	// return any_type(mut p, bp)

	pos := p.cur().pos()
	// If the type is a function
	if p.match(.key_fn) {
		return p.fn_type(bp) or { return p.error_type('(${@FILE_LINE}) ${err.msg()}', pos: pos) }
	}
	// NUD
	primitive_type := p.cur()
	p.expect(.ident) or {
		return p.error_type('(${@FILE_LINE}) could not parse primitive type: ${err.msg()}',
			pos: pos
		)
	}
	type := w.Type.from(primitive_type.lexeme) or {
		// NOTE: user types
		return p.user_types[primitive_type.lexeme] or {
			return p.error_type('(${@FILE_LINE}) primitive type conversion failed: ${err.msg()}',
				pos: pos
			)
		}
	}

	return ast.PrimitiveType{
		type: type
	}
}

pub fn any_type(mut p Parser, bp BindingPower) ast.Type {
	mut tok := p.cur()

	nud_fn := p.type_nud_lu[tok.kind] or {
		return p.error_type('(${@FILE_LINE}) no (NUD) type lookup for Kind.${tok.kind} (${tok.lexeme})',
			pos: tok.pos()
		)
	}

	mut left := nud_fn(mut p)
	tok = p.cur()
	for int(p.type_bp_lu[tok.kind]) > int(bp) {
		tok = p.cur()
		led_fn := p.type_led_lu[tok.kind] or {
			$if debug {
				eprintln('${@FILE_LINE}: TODO: warning: no (LED) type lookup for Kind.${tok.kind}')
			}
			return left
		}

		left = led_fn(mut p, left, p.type_bp_lu[tok.kind])
	}

	return left
}

// pub fn symbol_type(mut p Parser) ast.Type {
// 	return ast.PrimitiveType{}
// }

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
		ast.IdentExpr {
			if expr.value.starts_with_capital() {
				ast.Type.primitive(.struct)
			} else {
				p.user_types[expr.value] or { return ast.Type.primitive(.unknown) } // TODO: faster and better solution!?
			}
		}
		ast.BinaryExpr {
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
		ast.FnExpr {
			expr.type // return type
		}
	}
}
