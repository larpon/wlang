// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import w

fn c_binop(lexeme string) string {
	return match lexeme {
		'and' { '&&' }
		'or' { '||' }
		else { lexeme }
	}
}

// rune_literal_bytes returns the bytes of a *rune* literal.
fn rune_literal_bytes(s string) []u8 {
	mut out := []u8{cap: s.len}
	mut i := 0
	for i < s.len {
		c := s[i]
		if c == `\\` && i + 1 < s.len {
			n := s[i + 1]
			match n {
				`n` {
					out << `\n`
				}
				`t` {
					out << `\t`
				}
				`r` {
					out << `\r`
				}
				`\\` {
					out << `\\`
				}
				`"` {
					out << `"`
				}
				`'` {
					out << `'`
				}
				`0` {
					out << 0
				}
				`\`` {
					out << `\``
				}
				else {
					out << c
					out << n
				}
			}
			i += 2
			continue
		}
		out << c
		i++
	}
	return out
}

fn c_integer_literal(value string) string {
	v := value.replace('_', '')
	signed, magnitude, _ := w.parse_integer_literal(v) or { return v }
	if magnitude > u64(9223372036854775807) {
		return '${magnitude}ULL' // exceeds i64 range
	}
	if signed > w.c_i32_max || signed < w.c_i32_min {
		return '${signed}LL' // exceeds i32 range
	}
	return signed.str()
}

fn c_octal_escape(mut sb []u8, c u8) {
	sb << `\\`
	sb << u8(`0`) + (c >> 6)
	sb << u8(`0`) + ((c >> 3) & 7)
	sb << u8(`0`) + (c & 7)
}

fn c_string_literal(value string) (string, int) {
	bytes := value.bytes()
	mut sb := []u8{cap: bytes.len + 2}
	sb << `"`
	for c in bytes {
		match c {
			`"` {
				sb << `\\`
				sb << `"`
			}
			`\\` {
				sb << `\\`
				sb << `\\`
			}
			`\n` {
				sb << `\\`
				sb << `n`
			}
			`\t` {
				sb << `\\`
				sb << `t`
			}
			`\r` {
				sb << `\\`
				sb << `r`
			}
			else {
				if c < 32 || c >= 127 {
					c_octal_escape(mut sb, c)
				} else {
					sb << c
				}
			}
		}
	}
	sb << `"`
	return sb.bytestr(), bytes.len
}

fn c_char_literal(value string) (string, int) {
	bytes := rune_literal_bytes(value)
	if bytes.len == 0 {
		return '0', 1
	}
	// ASCII fast path
	if bytes.len == 1 {
		return '${u32(bytes[0])}', 1
	}
	// Decode a single UTF-8 codepoint.
	mut cp := u32(0)
	b0 := bytes[0]
	if b0 < 0x80 {
		cp = u32(b0)
	} else if b0 & 0xE0 == 0xC0 && bytes.len >= 2 {
		cp = (u32(b0 & 0x1F) << 6) | u32(bytes[1] & 0x3F)
	} else if b0 & 0xF0 == 0xE0 && bytes.len >= 3 {
		cp = (u32(b0 & 0x0F) << 12) | (u32(bytes[1] & 0x3F) << 6) | u32(bytes[2] & 0x3F)
	} else if bytes.len >= 4 {
		cp = (u32(b0 & 0x07) << 18) | (u32(bytes[1] & 0x3F) << 12) | (u32(bytes[2] & 0x3F) << 6) | u32(bytes[3] & 0x3F)
	} else {
		cp = u32(b0)
	}
	return '${cp}', 1
}
