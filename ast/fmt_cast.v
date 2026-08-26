// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

import w
import w.types

// NOTE: `fmt` *remove* certain casts and the CAT *error* on them so both must agree on what "redundant" means :)

// array_init_elem_hint returns the element type `e`s entries are checked against and `true` if the first
// entry is the one stating that type (`[e1, e2]` infers it from `e1`).
pub fn array_init_elem_hint(a &AST, e ArrayInitExpr) (types.Type, bool) {
	if e.is_fixed {
		if e.type is types.FixedArray {
			return e.type.value_type, false
		}
		return e.type, false
	}
	if e.exprs.len == 0 {
		// `[]<elem>{len: .., init: ..}`
		return e.type, false
	}
	first := a.expr(e.exprs[0])
	if first is CastExpr {
		return first.type, true
	}
	return types.c_type_unknown, false
}

// map_init_kv_hint returns the key and value types `e`s pairs *after the first pairs* (that dictates the types).
pub fn map_init_kv_hint(a &AST, e MapInitExpr) (types.Type, types.Type) {
	if e.kv_exprs.len == 0 {
		// `#[<key>]<value>{}` has no pairs to check
		return types.c_type_unknown, types.c_type_unknown
	}
	return cast_type_or_unknown(a, e.kv_exprs[0].key), cast_type_or_unknown(a, e.kv_exprs[0].value)
}

// enum_value_shorthand returns `.field` shorthand of enum `id`, `none` otherwise.
pub fn enum_value_shorthand(a &AST, id ExprId, hint types.Type) ?string {
	if id == c_nothing || hint.refs() > 0 {
		return none
	}
	type_ident := match hint {
		types.Deferred {
			if hint.poly_args.len > 0 {
				return none
			}
			hint.ident
		}
		types.Enum {
			hint.ident
		}
		else {
			return none
		}
	}
	return enum_tail_shorthand(a, id, type_ident)
}

// array_first_enum_chain returns the `<Enum>` / `<module>.<Enum>` prefix of a short literal *first* entry, `''` otherwise.
pub fn array_first_enum_chain(a &AST, e ArrayInitExpr) string {
	if e.is_fixed || e.exprs.len < 2 {
		return ''
	}
	first := a.expr(e.exprs[0])
	if first is MemberExpr {
		if first.dyn_ident != c_nothing {
			return ''
		}
		chain := member_chain_ident(a, first.left) or { return '' }
		if w.is_type_ident(chain.all_after_last('.')) {
			return chain
		}
	}
	return ''
}

// enum_tail_shorthand returns the `.field` shorthand of `id`, if `id` is a member access with the `chain` prefix, `none` otherwise.
pub fn enum_tail_shorthand(a &AST, id ExprId, chain string) ?string {
	if chain == '' {
		return none
	}
	expr := a.expr(id)
	if expr is MemberExpr {
		if expr.dyn_ident != c_nothing {
			return none
		}
		left := member_chain_ident(a, expr.left) or { return none }
		if left == chain {
			return '.${expr.ident}'
		}
	}
	return none
}

fn member_chain_ident(a &AST, id ExprId) ?string {
	expr := a.expr(id)
	if expr is IdentExpr {
		return expr.value
	}
	if expr is MemberExpr {
		if expr.dyn_ident != c_nothing {
			return none
		}
		left := member_chain_ident(a, expr.left)?
		return '${left}.${expr.ident}'
	}
	return none
}

// cast_type_or_unknown returns the type `id` casts to, if `id` is a cast, `types.c_type_unknown` otherwise.
fn cast_type_or_unknown(a &AST, id ExprId) types.Type {
	expr := a.expr(id)
	if expr is CastExpr {
		return expr.type
	}
	return types.c_type_unknown
}

// redundant_cast_operand returns the *operand* of `id`, if `id` is a `T(<literal>)` cast that `hint` provides, `none` otherwise.
pub fn redundant_cast_operand(a &AST, id ExprId, hint types.Type) ?ExprId {
	if id == c_nothing {
		return none
	}
	target := hint.native_scalar_wtype() or { return none }
	expr := a.expr(id)
	if expr is CastExpr {
		cast_target := expr.type.native_scalar_wtype() or { return none }
		if cast_target == target && literal_needs_no_cast(a, expr.expr, target) {
			return expr.expr
		}
	}
	return none
}

// strip_redundant_cast returns the *operand* of `id`, if `id` is a cast `hint` provides, `id` otherwise.
fn strip_redundant_cast(a &AST, id ExprId, hint types.Type) ExprId {
	return redundant_cast_operand(a, id, hint) or { id }
}

// literal_needs_no_cast returns `true` if `id` is a `target` type number literal, `false` otherwise.
fn literal_needs_no_cast(a &AST, id ExprId, target w.Type) bool {
	expr := a.expr(id)
	if expr is PrefixExpr {
		if expr.operator.kind != .dash {
			return false
		}
		inner := a.expr(expr.right)
		if inner is BasicLitExpr {
			return number_literal_matches(inner, target)
		}
		return false
	}
	if expr is BasicLitExpr {
		return number_literal_matches(expr, target)
	}
	return false
}

// number_literal_matches returns `true` if `target` type can be just the `lit` literal, `false` otherwise.
fn number_literal_matches(lit BasicLitExpr, target w.Type) bool {
	return match lit.kind {
		.integer { true }
		.float { target in [w.Type.f32, .f64] }
		else { false }
	}
}
