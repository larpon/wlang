module parser

import w
import w.ast
import w.types

pub fn (mut p Parser) fn_type() !types.FnType {
	// Prefix/NUD
	p.expect(.lpar) or {
		return error('(${@FILE_LINE}) failed parsing function type: ${err.msg()}')
	}
	mut parameters := []types.Parameter{}
	for p.cur().kind != .rpar {
		if p.peek(1).kind == .ident {
			p.match(.ident) // Ignore identifiers
		}

		type := p.type()
		parameters << types.Parameter{
			ident: '??TODO??'
			type:  type
		}
		// TODO: limit amount of arguments!?
		if p.match(.comma) {
			continue
		}
		break
	}

	p.expect(.rpar) or {
		return error('(${@FILE_LINE}) could not parse end of function type expression ${err.msg()}')
	}

	mut return_type := types.c_type_void
	if p.cur().kind in [.ident, .key_fn] {
		return_type = p.type()
	}

	return types.FnType{
		params:      parameters
		return_type: return_type
	}
}

pub fn (mut p Parser) type() types.Type {
	pos := p.cur().pos()
	// If the type is a function
	if p.match(.key_fn) {
		return p.fn_type() or { return p.error_type('(${@FILE_LINE}) ${err.msg()}', pos: pos) }
	}

	mut type := w.Type.unknown
	// Prefix/NUD
	type_ident := p.cur()
	if p.match(.ident) {
		if type_ident.lexeme.starts_with_capital() {
			type_opt, _ := p.facts.find_type(type_ident.lexeme, p.facts.key)
			if type_opt != none {
				return type_opt
			} else {
				return types.Err{
					value: w.WError{
						text: '(${@FILE_LINE}) unknown type for ident "${type_ident.lexeme}"'
					}
				}
			}
		} else if type_ident.lexeme == 'string' {
			return types.Type(types.String(0))
		} else {
			type = w.Type.from(type_ident.lexeme) or {
				return p.error_type('(${@FILE_LINE}) primitive type conversion of "${type_ident.lexeme}" failed.',
					pos: pos
				)
			}
		}
	} else if p.match(.string) {
		return types.Type(types.String(0))
	} else {
		return p.error_type('(${@FILE_LINE}) could not parse primitive type from "${p.cur().kind}". Use, for example, `variable int` instead of just `variable`.',
			pos: pos
		)
	}

	assert type in w.c_primitives
	return types.Primitive{
		type: type
		// TODO: size
	}
}

// pub fn (mut p Parser) register_type(ident string, w_type w.Type) {
// 	match w_type {
// 		.struct {
// 			p.types.register_ident(ident, ast.Type.user(ident, w_type))
// 		}
// 		else {
// 			p.types.register_ident(ident, ast.Type.primitive(w_type))
// 		}
// 	}
// }

pub fn (mut p Parser) infer_type_from_expr(expr ast.Expr) types.Type {
	return match expr {
		ast.ErrorExpr {
			types.Err{
				value: expr.value
			}
		}
		ast.BoolLitExpr {
			types.primitive(.bool)
		}
		ast.IntegerLitExpr {
			types.primitive(.int)
		}
		ast.FloatLitExpr {
			types.primitive(.f64)
		}
		ast.StringExpr {
			types.String(0)
		}
		ast.StructInitExpr {
			panic('Unexpected ${expr}')
			// type_opt, _ := p.facts.find_type(expr.type_ident, p.facts.key)
			// if type_opt != none {
			// 	type_opt
			// } else {
			// 	types.Err{
			// 		value: w.WError{
			// 			text: '(${@FILE_LINE}) unknown type for ident "${expr.type_ident}"'
			// 		}
			// 	}
			// }
		}
		ast.ArrayInitExpr {
			expr.type
		}
		ast.MapInitExpr {
			panic('Unexpected ${expr}')
			// types.Map{
			// 	key_type:   expr.key_type
			// 	value_type: expr.value_type
			// }
		}
		ast.IdentExpr {
			type_opt, _ := p.facts.find_type(expr.value, p.facts.key)
			if type_opt != none {
				type_opt
			} else {
				types.Err{
					value: w.WError{
						text: '(${@FILE_LINE}) unknown type for ident "${expr.value}"'
					}
				}
			}
		}
		ast.InfixExpr {
			// <left> +/-/>/< <right>
			if expr.operator.kind in [.and, .or, .not, .boolean_or_assign, .boolean_and_assign,
				.eq, .ne, .gt, .lt, .ge, .le] {
				types.Type(types.primitive(.bool))
			} else {
				p.infer_type_from_expr(expr.left)
			}
		}
		ast.PrefixExpr {
			// !/+/-<right>
			panic('Unexpected ${expr}')
			// mut typ := types.Type(types.primitive(.unknown))
			// if expr.operator.kind == .not {
			// 	typ = types.primitive(.bool)
			// } else {
			// 	typ = p.infer_type_from_expr(expr.right)
			// }
			// typ
		}
		ast.AssignExpr {
			// <left> = <right>
			panic('Unexpected ${expr}')
			// p.infer_type_from_expr(expr.right)
		}
		ast.CallExpr {
			// <callee>(...)
			panic('Unexpected ${expr}')
			// p.infer_type_from_expr(expr.callee) // TODO: figure out/check if this is correct
		}
		ast.IndexExpr {
			// <left>[<index>]
			panic('Unexpected ${expr}')
			// p.infer_type_from_expr(expr.left) // TODO: figure out/check if this is correct
		}
		ast.MemberExpr {
			// <left>.<ident>
			panic('Unexpected ${expr}')
			// types.primitive(.unknown) // TODO: should be figured out by the types system
		}
		ast.GroupExpr {
			// (<expr>)
			panic('Unexpected ${expr}')
			// p.infer_type_from_expr(expr.expr) // TODO: figure out/check if this is correct
		}
		ast.FnExpr {
			panic('Unexpected ${expr}')
			// expr.type()
		}
		// ast.Comment {
		// 	ast.Type.primitive(.comment)
		// }
	}
}
