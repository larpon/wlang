// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

pub alias rune = u32

// str returns the UTF-8 encoding of the code point as a `string`.
@[shadow]
pub fn (c rune) str(a mem.Allocator) string {
	return __utf8_encode_rune(u32(c), a)
}

// __utf8_encode_rune returns the UTF-8 encoding of code point `c` as a `string`.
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
	for _, r in runes {
		n :: int(r.length_in_bytes())
		if n > 0 {
			size += n
		}
	}
	buf := alloc.alloc(u64(size + 1))
	off := 0
	for _, r in runes {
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
