// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import w

fn c_binop(lexeme string) string {
	return match lexeme {
		'and' { '&&' }
		'or' { '||' }
		else { lexeme }
	}
}

// rune_literal_bytes returns the bytes of a *rune* literal.
fn rune_literal_bytes(s string, al mem.Allocator) []u8 {
	out := []u8{cap: int(s.len), @allocator: al}
	i := 0
	for i < int(s.len) {
		c :: s.at(i)
		if c == `\\` && i + 1 < int(s.len) {
			n :: s.at(i + 1)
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
					out << u8(0)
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

fn c_integer_literal(value string, al mem.Allocator) string {
	if value.len > 0 && value.len <= 9 && (value.len == 1 || value.str[0] != `0`) {
		plain := true
		for i := 0; i < int(value.len); i++ {
			ch :: value.str[i]
			if ch < `0` || ch > `9` {
				plain = false
				break
			}
		}
		if plain {
			return value
		}
	}
	v := value.replace('_', '', al)
	parsed :: w.parse_integer_literal(v, al) or { return v }
	if parsed.magnitude > u64(9223372036854775807) {
		return '${parsed.magnitude}ULL'@(al) // exceeds i64 range
	}
	if parsed.signed > i64(2147483647) || parsed.signed < i64(-2147483648) {
		return '${parsed.signed}LL'@(al) // exceeds i32 range
	}
	return '${parsed.signed}'@(al)
}

fn c_octal_escape(sb strings.Builder, c u8) {
	sb.write_byte(`\\`)
	sb.write_byte(u8(`0`) + (c >> 6))
	sb.write_byte(u8(`0`) + ((c >> 3) & 7))
	sb.write_byte(u8(`0`) + (c & 7))
}

fn c_string_literal(value string, al mem.Allocator) string {
	sb := strings.new_builder(int(value.len) + 2, al)
	sb.write_byte(`"`)
	i := 0
	for i < int(value.len) {
		c := value.at(i)
		match c {
			`"` {
				sb.write_byte(`\\`)
				sb.write_byte(`"`)
			}
			`\\` {
				sb.write_byte(`\\`)
				sb.write_byte(`\\`)
			}
			`\n` {
				sb.write_byte(`\\`)
				sb.write_byte(`n`)
			}
			`\t` {
				sb.write_byte(`\\`)
				sb.write_byte(`t`)
			}
			`\r` {
				sb.write_byte(`\\`)
				sb.write_byte(`r`)
			}
			else {
				if c < 32 || c >= 127 {
					c_octal_escape(sb, c)
				} else {
					sb.write_byte(c)
				}
			}
		}
		i++
	}
	sb.write_byte(`"`)
	out :: sb.clone(al)
	sb.free()
	return out
}

// is_c_value_stmt returns `true` if C expression statement `expr` is a value C warns about, like a cast or a var.
fn is_c_value_stmt(expr string) bool {
	if expr.len == 0 {
		return false
	}
	if expr.starts_with('(') {
		return true
	}
	for i := 0; i < int(expr.len); i++ {
		if !is_c_ident_char(expr.at(i)) {
			return false
		}
	}
	return true
}

// c_cond_text returns C expression `expr` without the parens around all of it, `if (...)` has its own.
fn c_cond_text(expr string, al mem.Allocator) string {
	last :: int(expr.len) - 1
	// a statement expression `({ ... })` keeps its parens
	if last < 1 || expr.at(0) != `(` || expr.at(last) != `)` || expr.at(1) == `{` {
		return expr
	}
	depth := 0
	quote :u8= 0
	for i := 0; i < last; i++ {
		c := expr.at(i)
		if quote != 0 {
			if c == `\\` {
				i++
			} else if c == quote {
				quote = 0
			}
		} else if c == `"` || c == `'` {
			quote = c
		} else if c == `(` {
			depth++
		} else if c == `)` {
			depth--
			// first paren is closed before the end, like `(a) == (b)`
			if depth == 0 {
				return expr
			}
		}
	}
	return expr.substr(1, last, al)
}

fn c_char_literal(value string, al mem.Allocator) string {
	bytes := rune_literal_bytes(value, al)
	defer {
		bytes.free()
	}
	if bytes.len == 0 {
		return '0'
	}
	// ASCII fast path
	if bytes.len == 1 {
		return '${u32(bytes[0])}'@(al)
	}
	// Decode a single UTF-8 codepoint.
	cp := u32(0)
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
	return '${cp}'@(al)
}
