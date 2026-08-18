// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module types

import w

// NOTE: W's `rune` is a `Rune` not a primitive so deliberately missing
pub fn v_promotion_rank(kind w.Type) int {
	return match kind {
		.i8 { 5 }
		.i16 { 6 }
		.i32 { 7 }
		.int { 8 }
		.i64 { 9 }
		.isize { 10 }
		.u8 { 11 }
		.u16 { 12 }
		.u32 { 13 }
		.u64 { 14 }
		.usize { 15 }
		.f32 { 16 }
		.f64 { 17 }
		.char { 18 }
		.untyped_float { 27 } // V's `float_literal`
		.untyped_int { 28 } // V's `int_literal`
		else { 0 }
	}
}

// promote_num promotes two numeric types to a common type, or returns `none` if they cannot be promoted.
// ```
//	i8 → i16 → int → i64
//	               ↘     ↘
//	                 f32 → f64
//	               ↗     ↗
//	u8 → u16 → u32 → u64 ⬎
//	   ↘     ↘     ↘      ptr
//	i8 → i16 → int → i64 ⬏
// ```
// Small types are promoted only when they fit completely into the target type data range,
// so *widening* is *implicit* but *narrowing*, and *signed* to *unsigned*, are **not**.
pub fn promote_num(left w.Type, right w.Type) ?w.Type {
	mut hi := left
	mut lo := right
	mut hi_rank := v_promotion_rank(hi)
	mut lo_rank := v_promotion_rank(lo)
	if hi_rank == 0 || lo_rank == 0 {
		return none
	}
	// sort to save time
	if hi_rank < lo_rank {
		hi, lo = lo, hi
		hi_rank, lo_rank = lo_rank, hi_rank
	}
	// NOTE: comparisons rely on the order of the above
	if hi == .untyped_int {
		return lo
	} else if hi == .untyped_float {
		return if w.is_float_kind(lo) { lo } else { none }
	} else if w.is_float_kind(hi) {
		if hi == .f32 {
			return if lo in [w.Type.i64, .u64]! { none } else { hi }
		} else { // f64
			return hi
		}
	} else if lo_rank >= v_promotion_rank(.u8) { // both unsigned
		return hi
	} else if lo_rank >= v_promotion_rank(.i8) && hi_rank <= v_promotion_rank(.isize) { // both signed
		return if lo == .i64 { lo } else { hi }
	} else if hi == .u8 && lo_rank > v_promotion_rank(.i8) {
		return lo // unsigned u8 -> signed, if signed type is larger
	} else if hi == .u16 && lo_rank > v_promotion_rank(.i16) {
		return lo // unsigned u16 -> signed, if signed type is larger
	} else if hi == .u32 && lo_rank > v_promotion_rank(.int) {
		return lo // unsigned u32 -> signed, if signed type is larger
	} else if hi == .u64 && lo_rank >= v_promotion_rank(.i64) {
		return lo // unsigned u64 -> signed, if signed type is larger
	} else if hi == .usize && lo_rank >= v_promotion_rank(.isize) {
		return lo // unsigned usize -> signed, if signed type is larger
	}
	return none // signed -> unsigned not allowed
}

// can_be_promoted_to returns `true` if a number of type `actual` implicitly promotes to `expected`.
pub fn (actual Type) can_be_promoted_to(expected Type) bool {
	exp := expected.unwrap_alias()
	act := actual.unwrap_alias()
	// pointers are not numbers
	if exp.is_ref() || act.is_ref() {
		return false
	}
	exp_kind := exp.primitive() or { return false }
	act_kind := act.primitive() or { return false }
	// TODO:V lets `int` and `i32` be used interchangeably??
	if exp_kind in [w.Type.int, .i32]! && act_kind in [w.Type.int, .i32]! {
		return true
	}
	promoted := promote_num(exp_kind, act_kind) or { return false }
	return promoted == exp_kind
}

// combine_arithmetic_types returns the type of an infix (arithmetic / bitwise) expression.
pub fn combine_arithmetic_types(lt Type, rt Type) Type {
	l_float := lt is Primitive && w.is_float_kind(lt.type)
	r_float := rt is Primitive && w.is_float_kind(rt.type)
	l_int := lt is Primitive && w.is_integer_kind(lt.type)
	r_int := rt is Primitive && w.is_integer_kind(rt.type)
	if l_float && r_int {
		return lt
	}
	if r_float && l_int {
		return rt
	}
	lk := lt.untyped_kind() or { return lt }
	rk := rt.untyped_kind() or { return rt }
	if lk == .untyped_float || rk == .untyped_float {
		return Type(primitive(.untyped_float))
	}
	return lt
}
