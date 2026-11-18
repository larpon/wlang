// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strconv

// __u64_to_str builds the decimal `string` of `n` into a buffer filled from the end (port of V's `impl_i64_to_string`).
fn __u64_to_str(n u64, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	max :: 20
	buf := alloc.alloc(u64(max + 1)) // &u8
	buf[max] = 0
	index := max
	if n == 0 {
		index = index - 1
		buf[index] = u8(48) // '0'
	} else {
		m := n
		for m > u64(0) {
			index = index - 1
			buf[index] = u8(u64(48) + (m % u64(10))) // '0' + digit
			m = m / u64(10)
		}
	}
	slen := max - index
	mem.memmove(buf, buf + index, isize(slen + 1))
	return string{str: buf, len: u32(slen)}
}

fn __i64_to_str(n i64, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	max :: 21 // 20 digits + sign
	buf := alloc.alloc(u64(max + 1)) // &u8
	buf[max] = 0
	index := max
	neg :: n < 0
	// magnitude as u64, correct even at the most-negative value
	m := if neg { u64(-(n + 1)) + u64(1) } else { u64(n) }
	if m == 0 {
		index = index - 1
		buf[index] = u8(48) // '0'
	} else {
		for m > u64(0) {
			index = index - 1
			buf[index] = u8(u64(48) + (m % u64(10))) // '0' + digit
			m = m / u64(10)
		}
	}
	if neg {
		index = index - 1
		buf[index] = u8(45) // '-'
	}
	slen := max - index
	mem.memmove(buf, buf + index, isize(slen + 1))
	return string{str: buf, len: u32(slen)}
}

// __u64_to_hex builds a zero-padded hexadecimal `string` of `nn`, `len` nibbles wide (port of V's `u64_to_hex`).
fn __u64_to_hex(nn u64, len int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := alloc.alloc(u64(len + 1)) // &u8
	buf[len] = 0
	n := nn
	i := len - 1
	for i >= 0 {
		d :: u8(n & u64(0xF))
		buf[i] = if d < u8(10) { d + u8(48) } else { d + u8(87) } // '0' / 'a' - 10
		n = n >> u64(4)
		i = i - 1
	}
	return string{str: buf, len: u32(len)}
}

// hex_padded returns `n` as lower case hex with at least `width` digits, padded with leading zeros.
pub fn (n u64) hex_padded(width int, a mem.Allocator) string {
	digits := 1
	v := n >> u64(4)
	for v != 0 {
		digits++
		v = v >> u64(4)
	}
	return __u64_to_hex(n, if digits > width { digits } else { width }, a)
}

fn __u64_to_hex_no_leading_zeros(nn u64, len int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := alloc.alloc(u64(len + 1)) // &u8
	buf[len] = 0
	n := nn
	i := len - 1
	for i >= 0 {
		d :: u8(n & u64(0xF))
		buf[i] = if d < u8(10) { d + u8(48) } else { d + u8(87) } // '0' / 'a' - 10
		n = n >> u64(4)
		if n == u64(0) {
			break
		}
		i = i - 1
	}
	res_len :: len - i
	mem.memmove(buf, buf + i, isize(res_len + 1))
	return string{str: buf, len: u32(res_len)}
}

pub fn ptr_str(p &void, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	if p == nil {
		// NOTE: heap copy so the caller can free the result like every other `str()` return in W
		return 'nil'.clone(alloc)
	}
	return __u64_to_hex_no_leading_zeros(u64(p), 16, alloc)
}

// str returns `f64` as `string`
@[inline]
pub fn (n f64) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return strconv.f64_str(n, alloc)
}

// str returns `f32` as `string`
@[inline]
pub fn (n f32) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return strconv.f32_str(n, alloc)
}

// str returns the hex string of the address held in `p`
pub fn (p &void) str(a mem.Allocator) string {
	if p == nil {
		return 'nil'
	}
	return __u64_to_hex_no_leading_zeros(u64(p), 16, a)
}

// str returns the hex string of the address held in `p`
pub fn (p &u8) str(a mem.Allocator) string {
	if p == nil {
		return 'nil'
	}
	return __u64_to_hex_no_leading_zeros(u64(p), 16, a)
}

// str returns the hex string of the address held in `p`
pub fn (p &char) str(a mem.Allocator) string {
	if p == nil {
		return 'nil'
	}
	return __u64_to_hex_no_leading_zeros(u64(p), 16, a)
}

// str returns `int` as `string`.
pub fn (n int) str(a mem.Allocator) string {
	return __i64_to_str(i64(n), a)
}

// str returns `i64` as `string`.
@[inline]
pub fn (n i64) str(a mem.Allocator) string {
	return __i64_to_str(n, a)
}

// str returns `i32` as `string`.
pub fn (n i32) str(a mem.Allocator) string {
	return __i64_to_str(i64(n), a)
}

// str returns `i16` as `string`.
pub fn (n i16) str(a mem.Allocator) string {
	return __i64_to_str(i64(n), a)
}

// str returns `i8` as `string`.
pub fn (n i8) str(a mem.Allocator) string {
	return __i64_to_str(i64(n), a)
}

// str returns `isize` as `string`.
pub fn (n isize) str(a mem.Allocator) string {
	return __i64_to_str(i64(n), a)
}

// str returns `u64` as `string`.
@[inline]
pub fn (n u64) str(a mem.Allocator) string {
	return __u64_to_str(n, a)
}

// str returns `u32` as `string`.
@[inline]
pub fn (n u32) str(a mem.Allocator) string {
	return __u64_to_str(u64(n), a)
}

// str returns `u16` as `string`.
pub fn (n u16) str(a mem.Allocator) string {
	return __u64_to_str(u64(n), a)
}

// str returns `u8` as `string`.
pub fn (n u8) str(a mem.Allocator) string {
	return __u64_to_str(u64(n), a)
}

// str returns `usize` as `string`.
pub fn (n usize) str(a mem.Allocator) string {
	return __u64_to_str(u64(n), a)
}

// hex returns `u8` as `string`.
pub fn (n u8) hex(a mem.Allocator) string {
	if n == 0 {
		return '00'
	}
	return __u64_to_hex(u64(n), 2, a)
}

// to_lower returns ASCII letter `c` in lower case.
@[inline]
pub fn (c u8) to_lower() u8 {
	return if c >= `A` && c <= `Z` { c + 32 } else { c }
}

// hex returns `i8` as `string`.
pub fn (n i8) hex(a mem.Allocator) string {
	if n == 0 {
		return '00'
	}
	return __u64_to_hex(u64(n), 2, a)
}

// hex returns `u16` as `string`.
pub fn (n u16) hex(a mem.Allocator) string {
	if n == 0 {
		return '0'
	}
	return __u64_to_hex_no_leading_zeros(u64(n), 4, a)
}

// hex returns `i16` as `string`.
pub fn (n i16) hex(a mem.Allocator) string {
	return u16(n).hex(a)
}

// hex returns `u32` as `string`.
pub fn (n u32) hex(a mem.Allocator) string {
	if n == 0 {
		return '0'
	}
	return __u64_to_hex_no_leading_zeros(u64(n), 8, a)
}

// hex returns `i32` as `string`.
pub fn (n i32) hex(a mem.Allocator) string {
	return u32(n).hex(a)
}

// hex returns `int` as `string`.
pub fn (n int) hex(a mem.Allocator) string {
	return u32(n).hex(a)
}

// hex returns `u64` as `string`.
pub fn (n u64) hex(a mem.Allocator) string {
	if n == 0 {
		return '0'
	}
	return __u64_to_hex_no_leading_zeros(n, 16, a)
}

// hex returns `i64` as `string`.
pub fn (n i64) hex(a mem.Allocator) string {
	return u64(n).hex(a)
}

// str returns `char` as text, like `char` string interpolation.
pub fn (c char) str(a mem.Allocator) string {
	return __utf8_encode_rune(u32(c), a)
}

// hex returns `char` as `string`.
pub fn (c char) hex(a mem.Allocator) string {
	if c == 0 {
		return '00'
	}
	return __u64_to_hex(u64(c), 2, a)
}

// is_digit returns `true` if `c` is a digit `0`-`9`.
@[inline]
pub fn (c u8) is_digit() bool {
	return c >= `0` && c <= `9`
}

// is_letter returns `true` if `c` is an ASCII letter `a`-`z` or `A`-`Z`.
@[inline]
pub fn (c u8) is_letter() bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`)
}

// is_hex_digit returns `true` if `c` is a hexadecimal digit `0`-`9`, `a`-`f` or `A`-`F`.
@[inline]
pub fn (c u8) is_hex_digit() bool {
	return c.is_digit() || (c >= `a` && c <= `f`) || (c >= `A` && c <= `F`)
}

// is_capital returns `true`, if the byte is an ASCII / Latin capital letter.
@[inline]
pub fn (c u8) is_capital() bool {
	return c >= `A` && c <= `Z`
}

// is_space returns `true` if `c` is an ASCII white space byte.
@[inline]
pub fn (c u8) is_space() bool {
	return c == ` ` || c == `\t` || c == `\n` || c == `\r` || c == u8(11) || c == u8(12)
}

// utf8_char_len returns the byte count of the UTF-8 sequence led by `b`, or `1` if `b` is a continuation byte.
@[inline]
pub fn (b u8) utf8_char_len() int {
	return int(((u32(0xe5000000) >> ((b >> 3) & u8(0x1e))) & u32(3)) + 1)
}

// ascii_str returns `c` as a single character `string`.
pub fn (c u8) ascii_str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(2)
	new_str[0] = c
	new_str[1] = 0
	return string{
		str: new_str
		len: 1
	}
}

// int_min returns the smallest `int` of input `a` and `b`.
// Example: assert int_min(2,3) == 2
@[inline]
pub fn int_min(a int, b int) int {
	return if a < b { a } else { b }
}

// int_max returns the largest `int` of input `a` and `b`.
// Example: assert int_max(2,3) == 3
@[inline]
pub fn int_max(a int, b int) int {
	return if a > b { a } else { b }
}
