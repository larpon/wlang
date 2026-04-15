// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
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
		if p.match(.comma) {
			continue
		}
		break
	}

	if parameters.len > w.c_max_fn_parameters {
		return error('(${@FILE_LINE}) parameter list is longer than the allowed ${w.c_max_fn_parameters}')
	}

	p.expect(.rpar) or {
		return error('(${@FILE_LINE}) could not parse end of function type expression ${err.msg()}')
	}

	mut return_type := types.c_type_void
	if p.cur().kind in [.ident, .key_fn, .amp] {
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
	} else if p.match(.amp) {
		return types.Pointer{
			type: p.type()
		}
	}
	mut primitive_type := w.Type.unknown
	// Prefix/NUD
	type_ident := p.cur()
	if p.match(.ident) || (w.is_builtin_type(type_ident.lexeme) && p.match(type_ident.kind)) {
		if w.is_type_ident(type_ident.lexeme) {
			type_type, _ := p.facts.find_type_or_error(type_ident.lexeme, p.facts.key) or {
				return p.error_type('(${@FILE_LINE}) unknown type for ident "${type_ident.lexeme}": ${err.msg()}',
					pos: pos
				)
			}
			return type_type
		} else if type_ident.lexeme == 'string' || p.match(.string) {
			return types.c_type_string
		} else if type_ident.lexeme == 'void' {
			return types.c_type_void
		} else {
			primitive_type = w.Type.from(type_ident.lexeme) or {
				return p.error_type('(${@FILE_LINE}) primitive type conversion of "${type_ident.lexeme}" failed.',
					pos: pos
				)
			}
		}
	} else {
		return p.error_type('(${@FILE_LINE}) could not parse primitive type from "${p.cur().kind}". Use, for example, `variable int` instead of just `variable`.',
			pos: pos
		)
	}

	assert primitive_type in w.c_primitives
	return types.Primitive{
		type: primitive_type
		// TODO: size
	}
}

pub fn (mut p Parser) infer_type_from_expr(expr ast.Expr) types.Type {
	return match expr {
		ast.ErrorExpr {
			types.Err{
				value: expr.value
			}
		}
		ast.NilExpr {
			types.c_type_nil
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
		ast.UnionOrStructInitExpr {
			type_type, _ := p.facts.find_type_or_error(expr.type_ident, p.facts.key) or {
				return p.error_type('(${@FILE_LINE}) unknown type for struct/union init "${expr.type_ident}": ${err.msg()}',
					pos: expr.pos
				)
			}
			type_type
		}
		ast.ArrayInitExpr {
			types.Array{
				value_type: expr.type
			}
		}
		ast.MapInitExpr {
			panic('Unexpected ${expr}')
			// types.Map{
			// 	key_type:   expr.key_type
			// 	value_type: expr.value_type
			// }
		}
		ast.IdentExpr {
			type_type, _ := p.facts.find_type(expr.value, p.facts.key)
			if t := type_type {
				t
			} else {
				// Not a type name — look up as variable and return its declared type
				var_opt, _ := p.facts.find_var(expr.value, p.facts.key)
				if var_opt != none {
					var_opt.type
				} else {
					return p.error_type('(${@FILE_LINE}) unknown type for ident "${expr.value}"',
						pos: expr.pos
					)
				}
			}
		}
		ast.InfixExpr {
			// <left> +/-/>/< <right>
			if expr.operator.kind in [.and, .or, .not, .boolean_or_assign, .boolean_and_assign,
				.eq, .ne, .gt, .lt, .ge, .le] {
				types.Type(types.primitive(.bool))
			} else {
				p.infer_type_from_expr(p.ast.expr(expr.left))
			}
		}
		ast.PrefixExpr {
			match expr.operator.kind {
				.dash, .plus, .bit_not {
					// Handle: !/+/-/~<right>
					p.infer_type_from_expr(p.ast.expr(expr.right))
				}
				.amp {
					return p.error_type('`&Type{}` is not allowed inside array literals; declare a variable first: `p := &Type{}`, then use `[p, ...]`',
						pos: expr.pos
					)
				}
				else {
					panic('Unexpected ${expr}')
				}
			}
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
		ast.CompTimeExpr {
			panic('Unexpected ${expr}')
			// p.infer_type_from_expr(expr.expr)
		}
		ast.ContextExpr {
			panic('Unexpected ${expr}')
		}
		ast.EnumValueExpr {
			panic('Unexpected ${expr}')
		}
		ast.CompTimeConstExpr {
			panic('Unexpected ${expr}')
		}
		ast.IfExpr {
			panic('Unexpected ${expr}')
		}
		// ast.Comment {
		// 	ast.Type.primitive(.comment)
		// }
	}
}
