// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.types

// NOTE: `fmt` *remove* certain casts and the CAT *error* on them so both must agree on what "redundant" means :)

pub struct ArrayInitElemHintRetRes {
	tid               types.TypeId
	first_states_type bool
}

// array_init_elem_hint returns the element type `e`s entries are checked against and `true` if
// the first entry is the one stating that type (`[e1, e2]` infers it from `e1`).
// NOTE: port: W has no tuples
pub fn array_init_elem_hint(a &Ast, ts &types.Types, e Expr) ArrayInitElemHintRetRes {
	ai := e.data.array_ini
	if ai.is_fixed {
		rec := ts.get(ai.tid)
		if rec.kind == .fixed_array {
			return ArrayInitElemHintRetRes{
				tid: rec.data.fa.value_type
			}
		}
		return ArrayInitElemHintRetRes{
			tid: ai.tid
		}
	}
	if ai.exprs.len == 0 {
		// `[]<elem>{len: .., init: ..}`
		return ArrayInitElemHintRetRes{
			tid: ai.tid
		}
	}
	first := a.expr(ai.exprs[0])
	if first.kind == .cast_expr {
		return ArrayInitElemHintRetRes{
			tid:               first.data.group.tid
			first_states_type: true
		}
	}
	return ArrayInitElemHintRetRes{}
}

pub struct MapInitKvHintRetRes {
	key   types.TypeId // `0` = unknown
	value types.TypeId // `0` = unknown
}

// map_init_kv_hint returns the key and value types `e`s pairs *after the first pairs* (that dictates the types).
// NOTE: port: W has no tuples
pub fn map_init_kv_hint(a &Ast, e Expr) MapInitKvHintRetRes {
	if e.data.map_ini.kvs.len == 0 {
		// `#[<key>]<value>{}` has no pairs to check
		return MapInitKvHintRetRes{}
	}
	return MapInitKvHintRetRes{
		key:   cast_type_or_unknown(a, e.data.map_ini.kvs[0].key)
		value: cast_type_or_unknown(a, e.data.map_ini.kvs[0].value)
	}
}

// enum_value_shorthand returns `.field` shorthand of enum `id`, `none` otherwise.
pub fn enum_value_shorthand(a &Ast, ts &types.Types, id ExprId, hint types.TypeId, al mem.Allocator) ?string {
	if id == c_nothing || hint <= 0 || ts.get(hint).refs > 0 {
		return none
	}
	rec := ts.get(hint)
	type_ident := if rec.kind == .deferred {
		if rec.data.type_name.poly_args.len > 0 {
			return none
		}
		rec.data.type_name.ident
	} else if rec.kind == .enum_type {
		rec.data.en.ident
	} else {
		return none
	}
	return enum_tail_shorthand(a, id, type_ident, al)
}

// array_first_enum_chain returns the `<Enum>` / `<module>.<Enum>` prefix of a short literal *first* entry, `''` otherwise.
pub fn array_first_enum_chain(a &Ast, e Expr, al mem.Allocator) string {
	ai := e.data.array_ini
	if ai.is_fixed || ai.exprs.len < 2 {
		return ''
	}
	first := a.expr(ai.exprs[0])
	if first.kind == .member {
		if first.data.ident.dyn_ident != c_nothing {
			return ''
		}
		chain := member_chain_ident(a, first.data.ident.left, al) or { return '' }
		if w.is_type_ident(chain.all_after_last('.', al)) {
			return chain
		}
	}
	return ''
}

// enum_tail_shorthand returns the `.field` shorthand of `id`, if `id` is a member access with the `chain` prefix, `none` otherwise.
pub fn enum_tail_shorthand(a &Ast, id ExprId, chain string, al mem.Allocator) ?string {
	if chain == '' {
		return none
	}
	expr := a.expr(id)
	if expr.kind == .member {
		if expr.data.ident.dyn_ident != c_nothing {
			return none
		}
		left := member_chain_ident(a, expr.data.ident.left, al) or { return none }
		if left == chain {
			return '.${expr.data.ident.value}'@(al)
		}
	}
	return none
}

fn member_chain_ident(a &Ast, id ExprId, al mem.Allocator) ?string {
	expr := a.expr(id)
	if expr.kind == .ident {
		return expr.data.ident.value
	}
	if expr.kind == .member {
		if expr.data.ident.dyn_ident != c_nothing {
			return none
		}
		left := member_chain_ident(a, expr.data.ident.left, al)!
		return '${left}.${expr.data.ident.value}'@(al)
	}
	return none
}

// cast_type_or_unknown returns the type `id` casts to, if `id` is a cast, `0` (unknown) otherwise.
fn cast_type_or_unknown(a &Ast, id ExprId) types.TypeId {
	expr := a.expr(id)
	if expr.kind == .cast_expr {
		return expr.data.group.tid
	}
	return 0
}

// redundant_cast_operand returns the *operand* of `id`, if `id` is a `T(<literal>)` cast that `hint` provides, `none` otherwise.
pub fn redundant_cast_operand(a &Ast, ts &types.Types, id ExprId, hint types.TypeId) ?ExprId {
	if id == c_nothing || hint <= 0 {
		return none
	}
	target := ts.native_scalar_prim(hint) or { return none }
	expr := a.expr(id)
	if expr.kind == .cast_expr {
		cast_target := ts.native_scalar_prim(expr.data.group.tid) or { return none }
		if cast_target == target && literal_needs_no_cast(a, expr.data.group.left, target) {
			return expr.data.group.left
		}
	}
	return none
}

// strip_redundant_cast returns the *operand* of `id`, if `id` is a cast `hint` provides, `id` otherwise.
fn strip_redundant_cast(a &Ast, ts &types.Types, id ExprId, hint types.TypeId) ExprId {
	return redundant_cast_operand(a, ts, id, hint) or { id }
}

// literal_needs_no_cast returns `true` if `id` is a `target` type number literal, `false` otherwise.
fn literal_needs_no_cast(a &Ast, id ExprId, target types.Prim) bool {
	expr := a.expr(id)
	if expr.kind == .prefix {
		if expr.data.prefix.operator.kind != .dash {
			return false
		}
		inner := a.expr(expr.data.prefix.right)
		if inner.kind == .basic_lit {
			return number_literal_matches(inner, target)
		}
		return false
	}
	if expr.kind == .basic_lit {
		return number_literal_matches(expr, target)
	}
	return false
}

// number_literal_matches returns `true` if `target` type can be just the `lit` literal, `false` otherwise.
fn number_literal_matches(lit Expr, target types.Prim) bool {
	return match lit.data.lit.lit_kind {
		.integer { true }
		.float { target == .f32 || target == .f64 }
		else { false }
	}
}
