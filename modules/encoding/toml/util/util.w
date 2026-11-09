// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// is_key_char returns `true` if `c` is a valid key character.
@[inline]
pub fn is_key_char(c u8) bool {
	return c.is_letter() // `_` and `-` are identified when tokenizing
}

// is_ascii_control_character returns `true` if `byte_char` is an ASCII control character.
@[inline]
pub fn is_ascii_control_character(byte_char u8) bool {
	return byte_char <= 0x1f || byte_char == 0x7f
}

// is_illegal_ascii_control_character returns `true` if `byte_char` is an ASCII control character
// not allowed in TOML.
@[inline]
pub fn is_illegal_ascii_control_character(byte_char u8) bool {
	return byte_char != 0x09 && is_ascii_control_character(byte_char)
}

// printdbg prints `id` and `message` to stderr if the program is built with `-d trace_toml`.
pub fn printdbg(id string, message string) {
	$if @d.trace_toml {
		eprintln('${id} ${message}'@temp)
	}
}
