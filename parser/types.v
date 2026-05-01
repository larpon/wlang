// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
import w.facts as _ { Facts, ScopeKey }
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
	} else if p.match(.lsbr) {
		p.expect(.rsbr) or {
			return p.error_type('(${@FILE_LINE}) expected "]" after "[" in array type: ${err.msg()}',
				pos: pos
			)
		}
		return types.Array{
			value_type: p.type()
		}
	}
	mut primitive_type := w.Type.unknown
	// Prefix/NUD
	type_ident := p.cur()
	if p.match(.ident) || (w.is_complex_type_ident(type_ident.lexeme) && p.match(type_ident.kind)) {
		if type_ident.lexeme == w.c_builtin_string_ident {
			return types.c_type_string
		} else if type_ident.lexeme == w.c_builtin_rune_ident {
			return types.c_type_rune
		} else if type_ident.lexeme == w.c_builtin_void_ident {
			return types.c_type_void
		} else if w.is_type_ident(type_ident.lexeme) {
			type_type, _ := p.facts.find_type_or_error(type_ident.lexeme, p.facts.key) or {
				return p.error_type('(${@FILE_LINE}) unknown type for ident "${type_ident.lexeme}": ${err.msg()}',
					pos: pos
				)
			}
			return type_type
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

	assert primitive_type in w.c_typed_primitives
	return types.Primitive{
		type: primitive_type
		// TODO: size
	}
}

pub fn (mut p Parser) infer_type_from_expr(expr ast.Expr) types.Type {
	return infer_type_from_expr(p.facts, p.ast, p.facts.key, expr) or {
		return p.error_type(err.msg(), pos: expr.pos_bug())
	}
}

// infer_default_type_from_expr is `infer_type_from_expr` with the result reduced to its
// typed default.
// TODO: make all the wraps over this function more uniform/predictable
pub fn (mut p Parser) infer_default_type_from_expr(expr ast.Expr) types.Type {
	return p.infer_type_from_expr(expr).default_type()
}

// combine_arithmetic_types returns the type of an infix (arithmetic / bitwise) expression.
pub fn combine_arithmetic_types(lt types.Type, rt types.Type) types.Type {
	lk := lt.untyped_kind() or { return lt }
	rk := rt.untyped_kind() or { return rt }
	if lk == .untyped_float || rk == .untyped_float {
		return types.Type(types.primitive(.untyped_float))
	}
	return lt
}

// infer_type_from_expr returns the type of an expression if it can be:
// 1. inferred from a literal.
// 2. if the type system already has it recorded.
// TODO: make all the wraps over this function more uniform/predictable
pub fn infer_type_from_expr(facts &Facts, code_ast &ast.AST, key ScopeKey, expr ast.Expr) !types.Type {
	return match expr {
		ast.ErrorExpr {
			types.Err{
				value: expr.value
			}
		}
		ast.NilExpr {
			types.c_type_nil
		}
		ast.BasicLitExpr {
			// Literals *always* start untyped, they get a final type when used in context.
			// For example: `x :: 10` <- `x` could be any type of integer.
			match expr.kind {
				.bool { types.Type(types.primitive(.untyped_bool)) }
				.integer { types.Type(types.primitive(.untyped_int)) }
				.float { types.Type(types.primitive(.untyped_float)) }
				.string, .cstring { types.Type(types.primitive(.untyped_string)) }
				.rune { types.Type(types.primitive(.untyped_rune)) }
			}
		}
		ast.UnionOrStructInitExpr {
			type_type, _ := facts.find_type_or_error(expr.type_ident, key) or {
				return error('(${@FILE_LINE}) unknown type for struct/union init "${expr.type_ident}": ${err.msg()}')
			}
			type_type
		}
		ast.ArrayInitExpr {
			types.Array{
				value_type: expr.type
			}
		}
		ast.MapInitExpr {
			return error('(${@FILE_LINE}) type inference for MapInitExpr is not implemented')
			// types.Map{
			// 	key_type:   expr.key_type
			// 	value_type: expr.value_type
			// }
		}
		ast.IdentExpr {
			ident_key := ScopeKey.from_id(expr.scope_id)
			var_opt, _ := facts.find_var(expr.value, ident_key)
			if v := var_opt {
				v.type
			} else {
				type_opt, _ := facts.find_type(expr.value, ident_key)
				if t := type_opt {
					t
				} else {
					return error('(${@FILE_LINE}) unknown type for ident "${expr.value}"')
				}
			}
		}
		ast.InfixExpr {
			// <left> +/-/>/< <right>
			if expr.operator.kind in [.and, .or, .not, .boolean_or_assign, .boolean_and_assign] {
				types.Type(types.primitive(.untyped_bool))
			} else if expr.operator.kind in [.eq, .ne, .gt, .lt, .ge, .le] {
				// Comparisons of two untyped operands yield an untyped bool; otherwise typed bool.
				lt := infer_type_from_expr(facts, code_ast, key, code_ast.expr(expr.left))!
				rt := infer_type_from_expr(facts, code_ast, key, code_ast.expr(expr.right))!
				if lt.is_untyped() && rt.is_untyped() {
					types.Type(types.primitive(.untyped_bool))
				} else {
					types.Type(types.primitive(.bool))
				}
			} else {
				lt := infer_type_from_expr(facts, code_ast, key, code_ast.expr(expr.left))!
				rt := infer_type_from_expr(facts, code_ast, key, code_ast.expr(expr.right))!
				combine_arithmetic_types(lt, rt)
			}
		}
		ast.PrefixExpr {
			match expr.operator.kind {
				.dash, .plus, .bit_not {
					// Handle: !/+/-/~<right>
					infer_type_from_expr(facts, code_ast, key, code_ast.expr(expr.right))!
				}
				.amp {
					// TODO: but `[&ref, ...]` should probably be allowed at some point?
					return error('`&Type{}` is not allowed inside array literals; declare a variable first: `p := &Type{}`, then use `[p, ...]`')
				}
				else {
					return error('(${@FILE_LINE}) type inference for PrefixExpr operator `${expr.operator.kind}` is not implemented')
				}
			}
		}
		ast.CastExpr {
			expr.type
		}
		ast.AssignExpr {
			return error('(${@FILE_LINE}) type inference for AssignExpr is not implemented')
		}
		ast.CallExpr {
			return error('(${@FILE_LINE}) type inference for CallExpr is not implemented')
		}
		ast.IndexExpr {
			return error('(${@FILE_LINE}) type inference for IndexExpr is not implemented')
		}
		ast.MemberExpr {
			return error('(${@FILE_LINE}) type inference for MemberExpr is not implemented')
		}
		ast.GroupExpr {
			return error('(${@FILE_LINE}) type inference for GroupExpr is not implemented')
		}
		ast.FnExpr {
			return error('(${@FILE_LINE}) type inference for FnExpr is not implemented')
		}
		ast.CompTimeExpr {
			return error('(${@FILE_LINE}) type inference for CompTimeExpr is not implemented')
		}
		ast.ContextExpr {
			return error('(${@FILE_LINE}) type inference for ContextExpr is not implemented')
		}
		ast.EnumValueExpr {
			return error('(${@FILE_LINE}) type inference for EnumValueExpr is not implemented')
		}
		ast.CompTimeConstExpr {
			return error('(${@FILE_LINE}) type inference for CompTimeConstExpr is not implemented')
		}
		ast.IfExpr {
			return error('(${@FILE_LINE}) type inference for IfExpr is not implemented')
		}
	}
}
