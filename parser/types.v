module parser

import w
import ast

pub fn (mut p Parser) fn_type() !ast.FnType {
	// Prefix/NUD
	p.expect(.lpar) or {
		return error('(${@FILE_LINE}) failed parsing function type: ${err.msg()}')
	}
	mut parameters := []ast.Type{}
	for p.cur().kind != .rpar {
		if p.peek(1).kind == .ident {
			p.match(.ident) // Ignore identifiers
		}

		type := p.type()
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
		return_type = p.type()
	}

	return ast.FnType{
		params: parameters
		ret:    return_type
	}
}

pub fn (mut p Parser) type() ast.Type {
	pos := p.cur().pos()
	// If the type is a function
	if p.match(.key_fn) {
		return p.fn_type() or { return p.error_type('(${@FILE_LINE}) ${err.msg()}', pos: pos) }
	}

	mut type := w.Type.unknown
	// Prefix/NUD
	primitive_type := p.cur()
	if p.match(.ident) {
		type = w.Type.from(primitive_type.lexeme) or {
			return p.types.get_ident(primitive_type.lexeme) or {
				return p.error_type('(${@FILE_LINE}) primitive type conversion of "${primitive_type.lexeme}" failed.',
					pos: pos
				)
			}
		}
	} else if p.match(.string) {
		type = .string
	} else {
		return p.error_type('(${@FILE_LINE}) could not parse primitive type from "${p.cur().kind}". Use, for example, `var int` instead of just `var`.',
			pos: pos
		)
	}

	return ast.PrimitiveType{
		type: type
	}
}

pub fn (mut p Parser) register_type(ident string, w_type w.Type) {
	match w_type {
		.struct {
			p.types.register_ident(ident, ast.Type.user(ident, w_type))
		}
		else {
			p.types.register_ident(ident, ast.Type.primitive(w_type))
		}
	}
}

pub fn (mut p Parser) type_from_expr(expr ast.Expr) ast.Type {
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
		ast.StructInitExpr {
			expr.type
		}
		ast.ArrayInitExpr {
			expr.type
		}
		ast.MapInitExpr {
			expr.value_type // TODO: key value pair types???
		}
		ast.IdentExpr {
			if expr.value.starts_with_capital() {
				ast.Type.primitive(.struct)
			} else {
				p.types.get_ident(expr.value) or { return ast.Type.primitive(.unknown) } // TODO: faster and better solution!?
			}
		}
		ast.InfixExpr {
			// <left> +/-/>/< <right>
			mut typ := w.Type.unknown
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
			mut typ := w.Type.unknown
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
			// <callee>(...)
			p.type_from_expr(expr.callee) // TODO: figure out/check if this is correct
		}
		ast.IndexExpr {
			// <left>[<index>]
			typ := p.type_from_expr(expr.left).type // TODO: figure out/check if this is correct
			ast.Type.primitive(typ)
		}
		ast.MemberExpr {
			// <left>.<ident>
			p.types.get_ident(expr.ident) or { return ast.Type.primitive(.unknown) }
			// typ := p.type_from_expr(expr.left).type // TODO: figure out/check if this is correct
			// ast.Type.primitive(typ)
		}
		ast.GroupExpr {
			// (<expr>)
			typ := p.type_from_expr(expr.expr).type // TODO: figure out/check if this is correct
			ast.Type.primitive(typ)
		}
		ast.FnExpr {
			// expr.return_type // TODO: should be function *with* skeleton/definition ???
			ast.Type.primitive(.function)
		}
		// ast.Comment {
		// 	ast.Type.primitive(.comment)
		// }
	}
}
