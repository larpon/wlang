// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// W port of V's `strconv` string to f64 (atof.c.v). IEEE 754, limited to 18 significant digits.
// The code is inspired by Grzegorz Kraszewski's http://krashan.ppa.pl/articles/stringtofloat/
// See examples/ports/v/LICENCE

pub digits :: 18
pub double_plus_infinity :: u64(0x7FF0000000000000)
pub double_minus_infinity :: u64(0xFFF0000000000000)

c_ten :: u32(10)

// U96 replaces V's `(u32, u32, u32)` multi-return - one 96 bit integer as three u32 parts.
struct U96 {
	b2 u32
	b1 u32
	b0 u32
}

// lsr96 returns `s` shifted right one bit.
fn lsr96(s U96) U96 {
	return U96{
		b2: s.b2 >> 1
		b1: (s.b1 >> 1) | ((s.b2 & u32(1)) << 31)
		b0: (s.b0 >> 1) | ((s.b1 & u32(1)) << 31)
	}
}

// lsl96 returns `s` shifted left one bit.
fn lsl96(s U96) U96 {
	return U96{
		b2: (s.b2 << 1) | ((s.b1 & (u32(1) << 31)) >> 31)
		b1: (s.b1 << 1) | ((s.b0 & (u32(1) << 31)) >> 31)
		b0: s.b0 << 1
	}
}

// add96 returns the 96 bit sum of `s` and `d`.
fn add96(s U96, d U96) U96 {
	w0 := u64(s.b0) + u64(d.b0)
	w1 := (w0 >> u64(32)) + u64(s.b1) + u64(d.b1)
	w2 := (w1 >> u64(32)) + u64(s.b2) + u64(d.b2)
	return U96{
		b2: u32(w2)
		b1: u32(w1)
		b0: u32(w0)
	}
}

enum ParserState {
	ok
	pzero // no digits or number smaller than +-2^-1022
	mzero // number is negative, module smaller
	pinf // number is higher than +HUGE_VAL
	minf // number is lower than -HUGE_VAL
	invalid_number // invalid number, used for '#@%^' for example
	extra_char // extra char after number
}

pub struct PrepNumber {
	negative bool // `false` == positive number
	exponent int // power of 10 exponent
	mantissa u64 // integer mantissa
}

struct ParserRes {
	state ParserState
	pn    PrepNumber
}

// parser parses `s` into a number.
fn parser(s string) ParserRes {
	digx := 0
	result := ParserState.ok
	expneg := false
	expexp := 0
	i := 0
	mantissa := u64(0)
	exponent := 0
	negative := false
	slen := int(s.len)

	// skip spaces
	for i < slen && s.str[i].is_space() {
		i++
	}

	// check negatives
	if i < slen && s.str[i] == `-` {
		negative = true
		i++
	}

	// positive sign ignore it
	if i < slen && s.str[i] == `+` {
		i++
	}

	// read mantissa
	for i < slen && s.str[i].is_digit() {
		if digx < digits {
			mantissa *= u64(10)
			mantissa += u64(s.str[i] - u8(48)) // - `0`
			digx++
		} else if exponent < 2147483647 {
			exponent++
		}
		i++
	}

	// read mantissa decimals
	if i < slen && s.str[i] == `.` {
		i++
		for i < slen && s.str[i].is_digit() {
			if digx < digits {
				mantissa *= u64(10)
				mantissa += u64(s.str[i] - u8(48)) // - `0`
				exponent--
				digx++
			}
			i++
		}
	}

	// read exponent
	if i < slen && (s.str[i] == `e` || s.str[i] == `E`) {
		i++
		if i < slen {
			// exponent sign
			if s.str[i] == `+` {
				i++
			} else if s.str[i] == `-` {
				expneg = true
				i++
			}
			for i < slen && s.str[i].is_digit() {
				if expexp < 214748364 {
					expexp *= 10
					expexp += int(s.str[i] - u8(48)) // - `0`
				}
				i++
			}
		}
	}

	if expneg {
		expexp = -expexp
	}
	exponent += expexp
	if mantissa == u64(0) {
		if negative {
			result = ParserState.mzero
		} else {
			result = ParserState.pzero
		}
	} else if exponent > 309 {
		if negative {
			result = ParserState.minf
		} else {
			result = ParserState.pinf
		}
	} else if exponent < -328 {
		if negative {
			result = ParserState.mzero
		} else {
			result = ParserState.pzero
		}
	}
	pn := PrepNumber{
		negative: negative
		exponent: exponent
		mantissa: mantissa
	}
	if i == 0 && slen > 0 {
		return ParserRes{
			state: ParserState.invalid_number
			pn:    pn
		}
	}
	if i != slen {
		return ParserRes{
			state: ParserState.extra_char
			pn:    pn
		}
	}
	return ParserRes{
		state: result
		pn:    pn
	}
}

// converter returns a u64 with the bit image of `pn` (f64 number).
fn converter(pn PrepNumber) u64 {
	binexp := 92
	exponent := pn.exponent
	mask28 :: u32(0xF) << u32(28)
	result := u64(0)
	// working on 3 u32 to have 96 bit precision
	s := U96{
		b1: u32(pn.mantissa >> u64(32))
		b0: u32(pn.mantissa & u64(0x00000000FFFFFFFF))
	}
	if pn.mantissa == u64(0) && pn.exponent <= 0 {
		if pn.negative {
			return double_minus_zero
		}
		return double_plus_zero
	}
	// so we take the decimal exponent off
	for exponent > 0 {
		q := lsl96(s) // q = s * 2
		r := lsl96(q) // r = s * 4
		s = lsl96(r) // s = s * 8
		s = add96(s, q) // s = (s * 8) + (s * 2) = s * 10
		exponent--
		for (s.b2 & mask28) != u32(0) {
			s = lsr96(s)
			binexp++
		}
	}
	for exponent < 0 {
		for (s.b2 & (u32(1) << 31)) == u32(0) {
			s = lsl96(s)
			binexp--
		}
		// divide 96 bit mantissa by 10
		s2 := s.b2
		s1 := s.b1
		s0 := s.b0
		q2 := s2 / c_ten
		r1 := s2 % c_ten
		r2 := (s1 >> 8) | (r1 << 24)
		q1 := r2 / c_ten
		r1 = r2 % c_ten
		r2 = ((s1 & u32(0xFF)) << 16) | (s0 >> 16) | (r1 << 24)
		r0 := r2 / c_ten
		r1 = r2 % c_ten
		q1 = (q1 << 8) | ((r0 & u32(0x00FF0000)) >> 16)
		q0 := r0 << 16
		r2 = (s0 & u32(0xFFFF)) | (r1 << 16)
		q0 = q0 | (r2 / c_ten)
		s = U96{
			b2: q2
			b1: q1
			b0: q0
		}
		exponent++
	}
	// normalization, the 28th bit in b2 must be the leftmost one in the variable
	if s.b2 != u32(0) || s.b1 != u32(0) || s.b0 != u32(0) {
		for (s.b2 & mask28) == u32(0) {
			s = lsl96(s)
			binexp--
		}
	}

	// Subnormal (denormalized) numbers: binexp < -1022 (no implicit leading 1 bit)
	// mantissa is shifted right with rounding
	if binexp < -1022 && (s.b2 | s.b1) != u32(0) {
		shift := -1022 - binexp
		if shift > 60 {
			if pn.negative {
				return double_minus_zero
			}
			return double_plus_zero
		}
		shifted := ((u64(s.b2) << u64(32)) | u64(s.b1)) >> u64(shift)
		half := (shifted >> u64(7)) & u64(1) != u64(0)
		sticky := (shifted & u64(0x7F)) != u64(0) || (shifted >> u64(8)) & u64(1) != u64(0)
		q := (shifted >> u64(8)) + __bool_to_u64(half && sticky)
		return (q & u64(0x000FFFFFFFFFFFFF)) | (__bool_to_u64(pn.negative) << u64(63))
	}

	// rounding if needed ("round half to even")
	nbit :: 7
	check_round_bit :: u32(1) << u32(nbit)
	check_round_mask :: u32(0xFFFFFFFF) << u32(nbit)
	if (s.b1 & check_round_bit) != u32(0) {
		if (s.b1 & ~check_round_mask) != u32(0) {
			s = add96(s, U96{b1: check_round_bit})
		} else {
			if (s.b1 & (check_round_bit << u32(1))) != u32(0) {
				s = add96(s, U96{b1: check_round_bit})
			}
		}
		s = U96{
			b2: s.b2
			b1: s.b1 & check_round_mask
		}

		// recheck normalization
		if (s.b2 & (mask28 << u32(1))) != u32(0) {
			s = lsr96(s)
			binexp++
		}
	}

	// offset the binary exponent IEEE 754
	binexp += 1023
	if binexp > 2046 {
		if pn.negative {
			result = double_minus_infinity
		} else {
			result = double_plus_infinity
		}
	} else if binexp < 1 {
		if pn.negative {
			result = double_minus_zero
		} else {
			result = double_plus_zero
		}
	} else if s.b2 != u32(0) {
		binexs2 := u64(binexp) << u64(52)
		q := (u64(s.b2 & ~mask28) << u64(24)) | ((u64(s.b1) + u64(128)) >> u64(8)) | binexs2
		if pn.negative {
			q = q | (u64(1) << u64(63))
		}
		result = q
	}
	return result
}

@[params]
pub struct AtoF64Param {
	allow_extra_chars bool // allow extra characters after number
}

// atof64 parses `string` `s` and converts it to a f64 number.
pub fn atof64(s string, param AtoF64Param) !f64 {
	if s.len == 0 {
		return error('expected a number found an empty string')
	}
	r :: parser(s)
	u := u64(0)
	match r.state {
		.ok {
			u = converter(r.pn)
		}
		.pzero {
			u = double_plus_zero
		}
		.mzero {
			u = double_minus_zero
		}
		.pinf {
			u = double_plus_infinity
		}
		.minf {
			u = double_minus_infinity
		}
		.extra_char {
			if param.allow_extra_chars {
				u = converter(r.pn)
			} else {
				return error('extra char after number')
			}
		}
		.invalid_number {
			return error('not a number')
		}
	}
	x :: Uf64{
		u: u
	}
	return x.f
}
