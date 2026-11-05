// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// v_promotion_rank returns the numeric promotion rank of primitive `kind` (0 = not numeric).
// NOTE: W's `rune` is a `Rune` not a primitive so deliberately missing
pub fn v_promotion_rank(kind Prim) int {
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
		.untyped_float { 27 }
		.untyped_int { 28 }
		else { 0 }
	}

	// V's `float_literal`
	// V's `int_literal`
}

// is_float_kind returns `true` if `p` is a typed or untyped float (host `w.is_float_kind`).
@[inline]
pub fn (p Prim) is_float_kind() bool {
	return p == .f32 || p == .f64 || p == .untyped_float
}

// combine_arithmetic_types returns the primitive of an infix (arithmetic/bitwise) expression
// over primitive operands `lp`/`rp`. Mirrors `types.combine_arithmetic_types`; the caller
// handles non-primitive operands.
pub fn combine_arithmetic_types(lp Prim, rp Prim) Prim {
	l_float :: lp.is_float_kind()
	r_float :: rp.is_float_kind()
	l_int := lp.is_integer() || lp == .untyped_int || lp == .untyped_rune
	r_int := rp.is_integer() || rp == .untyped_int || rp == .untyped_rune
	if l_float && r_int {
		return lp
	}
	if r_float && l_int {
		return rp
	}
	if !lp.is_untyped() {
		return lp
	}
	if !rp.is_untyped() {
		return rp
	}
	if lp == .untyped_float || rp == .untyped_float {
		return .untyped_float
	}
	return lp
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
pub fn promote_num(left Prim, right Prim) ?Prim {
	hi := left
	lo := right
	hi_rank := v_promotion_rank(hi)
	lo_rank := v_promotion_rank(lo)
	if hi_rank == 0 || lo_rank == 0 {
		return none
	}
	// sort to save time
	if hi_rank < lo_rank {
		tmp :: hi
		hi = lo
		lo = tmp
		tmp_rank :: hi_rank
		hi_rank = lo_rank
		lo_rank = tmp_rank
	}
	// NOTE: comparisons rely on the order of the above
	if hi == .untyped_int {
		return lo
	} else if hi == .untyped_float {
		if lo.is_float_kind() {
			return lo
		}
		return none
	} else if hi.is_float_kind() {
		if hi == .f32 {
			if lo == .i64 || lo == .u64 {
				return none
			}
			return hi
		}
		// f64
		return hi
	} else if lo_rank >= v_promotion_rank(.u8) {
		// both unsigned
		return hi
	} else if lo_rank >= v_promotion_rank(.i8) && hi_rank <= v_promotion_rank(.isize) {
		// both signed
		if lo == .i64 {
			return lo
		}
		return hi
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
pub fn (ts &Types) can_be_promoted_to(actual TypeId, expected TypeId) bool {
	exp := ts.unwrap_alias(expected)
	act := ts.unwrap_alias(actual)
	// pointers are not numbers
	if ts.is_ref(exp) || ts.is_ref(act) {
		return false
	}
	exp_rec :: ts.get(exp)
	act_rec :: ts.get(act)
	if exp_rec.kind != .primitive || act_rec.kind != .primitive {
		return false
	}
	exp_kind := exp_rec.data.prim.prim
	act_kind := act_rec.data.prim.prim
	// TODO:V lets `int` and `i32` be used interchangeably??
	if (exp_kind == .int || exp_kind == .i32) && (act_kind == .int || act_kind == .i32) {
		return true
	}
	promoted :: promote_num(exp_kind, act_kind) or { return false }
	return promoted == exp_kind
}

// combine_arithmetic_type returns the type of an infix (arithmetic/bitwise) expression over the
// operands `lt`/`rt`.
pub fn (ts &Types) combine_arithmetic_type(lt TypeId, rt TypeId) TypeId {
	lrec := ts.get(lt)
	rrec := ts.get(rt)
	l_float :: lrec.kind == .primitive && lrec.data.prim.prim.is_float_kind()
	r_float :: rrec.kind == .primitive && rrec.data.prim.prim.is_float_kind()
	l_int := lrec.kind == .primitive && lrec.data.prim.prim.is_integer_kind()
	r_int := rrec.kind == .primitive && rrec.data.prim.prim.is_integer_kind()
	if l_float && r_int {
		return lt
	}
	if r_float && l_int {
		return rt
	}
	if lrec.kind != .primitive || !lrec.data.prim.prim.is_untyped() {
		return lt
	}
	if rrec.kind != .primitive || !rrec.data.prim.prim.is_untyped() {
		return rt
	}
	if lrec.data.prim.prim == .untyped_float || rrec.data.prim.prim == .untyped_float {
		return ts.add_primitive(.untyped_float)
	}
	return lt
}

// is_integer_kind returns `true` if `p` is a typed or untyped integer (host `w.is_integer_kind`).
@[inline]
pub fn (p Prim) is_integer_kind() bool {
	return p.is_integer() || p == .untyped_int || p == .untyped_rune
}

// is_signed_integer returns `true` if `p` is a signed integer (host `w.Type.is_signed_integer`).
@[inline]
pub fn (p Prim) is_signed_integer() bool {
	return p == .i8 || p == .i16 || p == .i32 || p == .int || p == .i64 || p == .isize || p == .untyped_int
}

// is_unsigned_integer returns `true` if `p` is an unsigned integer (host `w.Type.is_unsigned_integer`).
@[inline]
pub fn (p Prim) is_unsigned_integer() bool {
	return p == .u8 || p == .u16 || p == .u32 || p == .u64 || p == .usize || p == .char || p == .untyped_rune
}
