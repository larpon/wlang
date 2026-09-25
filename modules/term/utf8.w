// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENCE

// utf8_getchar returns an utf8 rune from standard input
pub fn utf8_getchar() ?int {
	c := input_character()
	if c == -1 {
		return none
	}
	len := utf8_len(u8(~c))
	if c < 0 {
		return 0
	} else if len == 0 {
		return c
	} else if len == 1 {
		return -1
	}
	uc := c & ((1 << (7 - len)) - 1)
	for i := 0; i + 1 < len; i++ {
		c2 := input_character()
		if c2 != -1 && (c2 >> 6) == 2 {
			uc = uc << 6
			uc = uc | (c2 & 63)
		} else if c2 == -1 {
			return 0
		} else {
			return -1
		}
	}
	return uc
}

// utf8_len calculates the length of a utf8 rune to read, according to its first byte.
pub fn utf8_len(c u8) int {
	b := 0
	x := c
	if (x & u8(240)) != u8(0) {
		// 0xF0
		x = x >> u8(4)
	} else {
		b += 4
	}
	if (x & u8(12)) != u8(0) {
		// 0x0C
		x = x >> u8(2)
	} else {
		b += 2
	}
	if (x & u8(2)) == u8(0) {
		// 0x02
		b++
	}
	return b
}
