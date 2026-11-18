// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

pub alias rune = u32

// str returns the UTF-8 encoding of the code point as a `string`.
@[shadow]
pub fn (c rune) str(a mem.Allocator) string {
	return __utf8_encode_rune(u32(c), a)
}

fn __utf8_encode_rune(c u32, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	n :: rune(c).length_in_bytes()
	size :: n + 1
	buf := alloc.alloc(u64(size))
	if n == 1 {
		buf[0] = u8(c)
	} else if n == 2 {
		buf[0] = u8(u32(0xC0) | (c >> u32(6)))
		buf[1] = u8(u32(0x80) | (c & u32(0x3F)))
	} else if n == 3 {
		buf[0] = u8(u32(0xE0) | (c >> u32(12)))
		buf[1] = u8(u32(0x80) | ((c >> u32(6)) & u32(0x3F)))
		buf[2] = u8(u32(0x80) | (c & u32(0x3F)))
	} else {
		buf[0] = u8(u32(0xF0) | (c >> u32(18)))
		buf[1] = u8(u32(0x80) | ((c >> u32(12)) & u32(0x3F)))
		buf[2] = u8(u32(0x80) | ((c >> u32(6)) & u32(0x3F)))
		buf[3] = u8(u32(0x80) | (c & u32(0x3F)))
	}
	buf[n] = u8(0)
	return string{str: buf, len: u32(n)}
}

// length_in_bytes returns the number of bytes needed to store the code point.
// length_in_bytes returns `-1` if the data is not a valid code point.
pub fn (c rune) length_in_bytes() i8 {
	code :: u32(c)
	if code <= 0x7F {
		return 1
	} else if code <= 0x7FF {
		return 2
	} else if 0xD800 <= code && code <= 0xDFFF {
		// between min and max for surrogates
		return -1
	} else if code <= 0xFFFF {
		return 3
	} else if code <= 0x10FFFF {
		// 0x10FFFF is the maximum valid unicode code point
		return 4
	}
	return -1
}

// runes returns the code points of the UTF-8 string `s`.
pub fn (s string) runes(a mem.Allocator) []rune {
	alloc :: __pick_allocator(a, context.@allocator)
	out := []rune{cap: int(s.len), @allocator: alloc}
	i := 0
	for i < int(s.len) {
		clen := s.str[i].utf8_char_len()
		if i + clen > int(s.len) {
			clen = int(s.len) - i
		}
		out << rune(__utf8_decode(s.str, i, clen))
		i += clen
	}
	return out
}

// str returns the UTF-8 encoding of `runes` as a `string`, invalid code points are left out.
pub fn (runes []rune) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	size := 0
	for r in runes {
		n :: int(r.length_in_bytes())
		if n > 0 {
			size += n
		}
	}
	buf := alloc.alloc(u64(size + 1))
	off := 0
	for r in runes {
		if r.length_in_bytes() > 0 {
			off += __utf8_encode(buf, off, u32(r))
		}
	}
	buf[size] = u8(0)
	return string{str: buf, len: u32(size)}
}

// TODO: unify and make a `slice` method with `@[param]` for returned data ownership... maybe range AND slice methods...
// range returns a copy of `runes[start..end]`.
pub fn (runes []rune) range(start int, end int, a mem.Allocator) []rune {
	alloc :: __pick_allocator(a, context.@allocator)
	out := []rune{cap: if end > start { end - start } else { 0 }, @allocator: alloc}
	for i := start; i < end; i++ {
		out << runes[i]
	}
	return out
}

// UTF8Rune is a raw, decoded, UTF-8 code point. As oppssed to `rune`, `UTF8Rune` also contains a `len` length field
// which makes it more suited for certain types of UTF-8 maneouvres.
// See also: `string.utf8_rune_at`
pub struct UTF8Rune {
	code rune // U+FFFD is used for invalid sequence
	len  u32 // amount of bytes in the sequence, 1 = invalid one, 0 = past end the string
}

// utf8_rune_at returns the `UTF8Rune` code point starting at byte `i` of `s`.
// NOTE: invalid or cut off sequence gives U+FFFD with `len` 1 (see also: UTF8Rune), so next call start at next byte.
// Overlong encodings, surrogates and code points above U+10FFFF are invalid. `i` past the end of `s` gives U+FFFD with `len` 0.
// This is useful for looping through long sequences of UTF-8 strings
pub fn (s string) utf8_rune_at(i u32) UTF8Rune {
	invalid :: UTF8Rune{
		code: 0xfffd
		len:  1
	}
	if i >= s.len {
		return UTF8Rune{
			code: 0xfffd
			len:  0
		}
	}
	c :: u32(s.str[i])
	if c < 0x80 {
		return UTF8Rune{
			code: c
			len:  1
		}
	}
	// range of second byte depends on first bytes - this rules out overlong forms, surrogates and > U+10FFFF ...
	n := u32(0)
	lo := u32(0x80)
	hi := u32(0xbf)
	if c >= 0xc2 && c <= 0xdf {
		n = 2
	} else if c >= 0xe0 && c <= 0xef {
		n = 3
		if c == 0xe0 {
			lo = 0xa0
		} else if c == 0xed {
			hi = 0x9f
		}
	} else if c >= 0xf0 && c <= 0xf4 {
		n = 4
		if c == 0xf0 {
			lo = 0x90
		} else if c == 0xf4 {
			hi = 0x8f
		}
	} else {
		return invalid
	}
	if i + n > s.len {
		return invalid
	}
	b1 :: u32(s.str[i + 1])
	if b1 < lo || b1 > hi {
		return invalid
	}
	code := ((c & (u32(0x7f) >> n)) << u32(6)) | (b1 & u32(0x3f))
	for k := u32(2); k < n; k++ {
		b :: u32(s.str[i + k])
		if (b & u32(0xc0)) != u32(0x80) {
			return invalid
		}
		code = (code << u32(6)) | (b & u32(0x3f))
	}
	return UTF8Rune{
		code: code
		len:  n
	}
}

// utf16_len returns the number of UTF-16 units of the code point, 2 above U+FFFF.
// An invalid code point counts as U+FFFD, 1 unit.
pub fn (c rune) utf16_len() int {
	return if u32(c) >= 0x10000 && u32(c) <= 0x10ffff { 2 } else { 1 }
}

// utf16 writes the UTF-16 units of the code point to `buf` and returns their count, 1 or 2 (see `utf16_len`).
// An invalid code point (a surrogate or above U+10FFFF) is written as U+FFFD.
pub fn (c rune) utf16(buf &u16) int {
	return __utf16_encode(buf, 0, u32(c))
}

// __utf16_encode writes the UTF-16 encoding of code point `c` into `buf` at `off` and returns the unit count.
fn __utf16_encode(buf &u16, off int, c u32) int {
	if (c >= 0xd800 && c <= 0xdfff) || c > 0x10ffff {
		buf[off] = u16(0xfffd)
		return 1
	}
	if c < 0x10000 {
		buf[off] = u16(c)
		return 1
	}
	v :: c - u32(0x10000)
	buf[off] = u16(u32(0xd800) + (v >> u32(10)))
	buf[off + 1] = u16(u32(0xdc00) + (v & u32(0x3ff)))
	return 2
}

// __utf16_rune_at returns the code point that starts at unit `i` of the `len` units of `wstr`.
// A surrogate pair gives one code point above U+FFFF, a lone surrogate gives U+FFFD.
fn __utf16_rune_at(wstr &u16, i int, len int) u32 {
	c :: u32(wstr[i])
	if c < 0xd800 || c > 0xdfff {
		return c
	}
	if c <= 0xdbff && i + 1 < len {
		c2 :: u32(wstr[i + 1])
		if c2 >= 0xdc00 && c2 <= 0xdfff {
			return u32(0x10000) + ((c - u32(0xd800)) << u32(10)) + (c2 - u32(0xdc00))
		}
	}
	return 0xfffd
}
