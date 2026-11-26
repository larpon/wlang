// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strconv
$import strings
$import encoding.toml.ast
$import encoding.toml.scanner

c_utf8_max :: 0x10FFFF // highest Unicode code point

// Decoder decodes the values of a tree of TOML `ast.Value`s.
pub struct Decoder {
	scanner &scanner.Scanner
}

// decode decodes the `ast.Value` `n` and all values in it.
pub fn (d &Decoder) decode(n &ast.Value) ! {
	match n.kind {
		.table {
			keys := []string{cap: n.table.values.len, @allocator: context.temp_allocator}
			for key, _ in n.table.values {
				keys << key
			}
			for key in keys {
				val := n.table.values[key]
				d.decode(&val)!
				n.table.values[key] = val
			}
		}
		.array {
			for i in 0..n.array.values.len {
				val := n.array.values[i]
				d.decode(&val)!
				n.array.values[i] = val
			}
		}
		.quoted {
			q := ast.Quoted{
				text:         n.text
				pos:          n.pos
				is_multiline: n.is_multiline
				quote:        n.quote
			}
			decode_quoted_escapes(&q)!
			n.text = q.text
		}
		.number {
			// `-nan` and `+nan` are both `nan`
			if n.text == '-nan' || n.text == '+nan' {
				n.text = 'nan'
			}
		}
		.date_time {
			n.text = decode_date_time(n.text)
		}
		else {}
	}
}

// decode_quoted_escapes replaces the escape sequences in the text of basic strings `q` with what they denote.
pub fn decode_quoted_escapes(q &ast.Quoted) ! {
	if q.quote != `"` {
		return
	}
	s := scanner.make_simple_text(q.text)
	decoded := strings.new_builder(int(q.text.len), context.temp_allocator)
	eat_whitespace := false
	for ch := s.next(); ch != scanner.end_of_text; ch = s.next() {
		ch_byte := u8(ch)
		if eat_whitespace && ch_byte.is_space() {
			continue
		}
		eat_whitespace = false
		if ch == `\\` {
			ch_next := u8(s.at())
			if q.is_multiline && ch_next.is_space() {
				eat_whitespace = true
				continue
			}
			escaped := match ch_next {
				`\\` { u8(`\\`) }
				`"` { u8(`"`) }
				`n` { u8(`\n`) }
				`t` { u8(`\t`) }
				`b` { u8(0x08) }
				`r` { u8(`\r`) }
				`f` { u8(0x0c) }
				else { u8(0) }
			}
			if escaped != 0 {
				decoded.write_u8(escaped)
				s.next()
				continue
			}
			if ch_next == `u` || ch_next == `U` {
				hex_digits_len := if ch_next == `U` { 8 } else { 4 }
				if is_hex_digits(s.text, s.pos + 1, hex_digits_len) {
					code_point := strconv.common_parse_int(s.text.substr(s.pos + 1, s.pos + 1 + hex_digits_len, context.temp_allocator), 16, 64, true, true) or { i64(-1) }
					if (code_point >= 0 && code_point <= 0xD7FF) || (code_point >= 0xE000 && code_point <= c_utf8_max) {
						decoded.write_rune(rune(code_point))
						s.skip_n(hex_digits_len + 1)
						continue
					}
				}
			}
		}
		decoded.write_u8(ch_byte)
	}
	q.text = decoded.clone(context.@allocator)
}

fn is_hex_digits(text string, start int, count int) bool {
	if start + count > int(text.len) {
		return false
	}
	for i in start..start + count {
		if !text[i].is_hex_digit() {
			return false
		}
	}
	return true
}

// decode_date_time returns `text` with a single digit fraction of a second padded to 3 digits.
fn decode_date_time(text string) string {
	if !text.contains('.') {
		return text
	}
	yymmddhhmmss := text.all_before('.', context.temp_allocator)
	rest := text.all_after('.', context.temp_allocator)
	z := if rest.contains('Z') { 'Z' } else { '' }
	ms := rest
	offset := ''
	if rest.contains('+') {
		offset = '+${rest.all_after('+', context.temp_allocator)}'@temp
		ms = rest.all_before('+', context.temp_allocator)
	} else if rest.contains('-') {
		offset = '-${rest.all_after('-', context.temp_allocator)}'@temp
		ms = rest.all_before('-', context.temp_allocator)
	}
	if z != '' {
		ms = ms.replace('Z', '', context.temp_allocator)
	}
	if ms.len > u32(1) {
		return text
	}
	padding := '0'.repeat(4 - int(ms.len), context.temp_allocator)
	return '${yymmddhhmmss}.${ms}${padding}${z}${offset}'
}
