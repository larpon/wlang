// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

fn is_space(c u8) bool {
	return c == ` ` || c == `\n` || c == `\r` || c == `\t`
}

// is_char returns `true` if `code` is a character allowed in XML 1.0 documents.
fn is_char(code u32) bool {
	return code == 0x9 || code == 0xA || code == 0xD || (code >= 0x20 && code <= 0xD7FF) || (code >= 0xE000 && code <= 0xFFFD) || (code >= 0x10000 && code <= 0x10FFFF)
}

fn is_name_start(c u8) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || c == `_` || c == `:`
}

fn is_name_char(c u8) bool {
	return is_name_start(c) || (c >= `0` && c <= `9`) || c == `-` || c == `.`
}

// is_name_start_code returns `true` if the non-ASCII character `code` can start an XML name.
fn is_name_start_code(code u32) bool {
	return (code >= 0xC0 && code <= 0xD6) || (code >= 0xD8 && code <= 0xF6) || (code >= 0xF8 && code <= 0x2FF) || (code >= 0x370 && code <= 0x37D) || (code >= 0x37F && code <= 0x1FFF) || (code >= 0x200C && code <= 0x200D) || (code >= 0x2070 && code <= 0x218F) || (code >= 0x2C00 && code <= 0x2FEF) || (code >= 0x3001 && code <= 0xD7FF) || (code >= 0xF900 && code <= 0xFDCF) || (code >= 0xFDF0 && code <= 0xFFFD) || (code >= 0x10000 && code <= 0xEFFFF)
}

// is_name_code returns `true` if the non-ASCII character `code` can be in an XML name.
fn is_name_code(code u32) bool {
	return is_name_start_code(code) || code == 0xB7 || (code >= 0x300 && code <= 0x36F) || (code >= 0x203F && code <= 0x2040)
}

// name_length returns the byte count of the name at byte `start` of `p`, or `0` if there is none.
fn name_length(p &u8, len int, start int, is_token bool) int {
	text := string{
		str: p
		len: u32(len)
	}
	pos := start
	for pos < len {
		c := p[pos]
		is_first := pos == start && !is_token
		if c < 0x80 {
			if (is_first && !is_name_start(c)) || (!is_first && !is_name_char(c)) {
				break
			}
			pos++
			continue
		}
		decoded := text.utf8_rune_at(u32(pos))
		if decoded.len <= 1 || (is_first && !is_name_start_code(u32(decoded.code)))
			|| (!is_first && !is_name_code(u32(decoded.code))) {
			break
		}
		pos += int(decoded.len)
	}
	return pos - start
}

// is_valid_name returns `true` if `name` is an XML name, like `android:name` or `uses-sdk`.
pub fn is_valid_name(name string) bool {
	return name.len > 0 && name_length(name.str, int(name.len), 0, false) == int(name.len)
}

fn colon_index(name string) int {
	for i in 0..int(name.len) {
		if name.str[i] == `:` {
			return i
		}
	}
	return -1
}

// local_name returns `name` without a prefix, for example, `name` in `android:name`.
pub fn local_name(name string) string {
	colon := colon_index(name)
	if colon < 0 {
		return name
	}
	return view(name.str, colon + 1, int(name.len))
}

// prefix returns prefix of `name`, for example, `android` in `android:name`, else `''`.
pub fn prefix(name string) string {
	colon := colon_index(name)
	if colon < 0 {
		return ''
	}
	return view(name.str, 0, colon)
}

// view returns bytes from `start` to `end` of `p` as a string in the memory of `p`.
// NOTE: careful that a view does not leave the XML code base without being cloned
fn view(p &u8, start int, end int) string {
	return string{
		str: p + start
		len: u32(end - start)
	}
}

fn equals_ignore_case(a string, b string) bool {
	if a.len != b.len {
		return false
	}
	for i in 0..int(a.len) {
		if to_lower_ascii(a.str[i]) != to_lower_ascii(b.str[i]) {
			return false
		}
	}
	return true
}

fn to_lower_ascii(c u8) u8 {
	if c >= `A` && c <= `Z` {
		return c + 32
	}
	return c
}

fn has_bytes_at(p &u8, len int, pos int, s string) bool {
	if pos + int(s.len) > len {
		return false
	}
	for i in 0..int(s.len) {
		if p[pos + i] != s.str[i] {
			return false
		}
	}
	return true
}
