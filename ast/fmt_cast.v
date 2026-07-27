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
			return number_literal_fits(inner, target, true)
		}
		return false
	}
	if expr is BasicLitExpr {
		return number_literal_fits(expr, target, false)
	}
	return false
}

// number_literal_fits returns `true` if `target` type is compatible with `lit`, `false` otherwise.
fn number_literal_fits(lit BasicLitExpr, target w.Type, negated bool) bool {
	return match lit.kind {
		.integer {
			value := if negated { '-${lit.value}' } else { lit.value }
			signed, magnitude, negative := w.parse_integer_literal(value) or { return false }
			target.integer_fits(signed, magnitude, negative)
		}
		.float {
			target in [w.Type.f32, .f64]
		}
		else {
			false
		}
	}
}
