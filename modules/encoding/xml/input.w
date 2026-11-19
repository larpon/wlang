// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

// InputText is a XML text decoded to UTF-8 with `\n` line ends.
struct InputText {
	text     string
	is_owned bool // `true` == `text` is allocated by the reader
	is_utf16 bool
}

// decode_input returns `text` decoded to UTF-8 with `\n` line ends.
fn decode_input(text string, a mem.Allocator) !InputText {
	p := text.str
	len := int(text.len)
	input := InputText{
		text: text
	}
	if len >= 2 && ((p[0] == 0xFE && p[1] == 0xFF) || (p[0] == 0xFF && p[1] == 0xFE)) {
		input.text = decode_utf16(p, 2, len, p[0] == 0xFE, a)!
		input.is_owned = true
		input.is_utf16 = true
	} else if len >= 4
		&& ((p[0] == `<` && p[1] == 0 && p[2] == `?` && p[3] == 0) || (p[0] == 0 && p[1] == `<` && p[2] == 0 && p[3] == `?`)) {
		input.text = decode_utf16(p, 0, len, p[0] == 0, a)!
		input.is_owned = true
		input.is_utf16 = true
	} else {
		has_bom := len >= 3 && p[0] == 0xEF && p[1] == 0xBB && p[2] == 0xBF
		if has_bom {
			input.text = view(p, 3, len)
		}
		encoding := declared_encoding(input.text)
		if !has_bom && (equals_ignore_case(encoding, 'iso-8859-1') || equals_ignore_case(encoding, 'latin1')) {
			input.text = decode_latin1(input.text, a)
			input.is_owned = true
		} else if encoding.len > 0 && !equals_ignore_case(encoding, 'utf-8')
			&& !(!has_bom && (equals_ignore_case(encoding, 'us-ascii') || equals_ignore_case(encoding, 'ascii'))) {
			return error('xml: encoding `${encoding}` is not supported or does not match the text'@error)
		}
	}
	has_cr := check_input(input.text) or {
		if input.is_owned {
			a.free(input.text.str)
		}
		return err
	}
	if has_cr {
		normalized := normalize_line_ends(input.text, a)
		if input.is_owned {
			a.free(input.text.str)
		}
		input.text = normalized
		input.is_owned = true
	}
	return input
}

fn declared_encoding(text string) string {
	if !text.starts_with('<?xml') {
		return ''
	}
	p := text.str
	len := int(text.len)
	for pos := 5; pos < len && p[pos] != `>`; pos++ {
		if !has_bytes_at(p, len, pos, 'encoding') {
			continue
		}
		pos += 8
		for pos < len && (is_space(p[pos]) || p[pos] == `=`) {
			pos++
		}
		if pos >= len || (p[pos] != `"` && p[pos] != `'`) {
			return ''
		}
		quote := p[pos]
		start := pos + 1
		for end := start; end < len; end++ {
			if p[end] == quote {
				return view(p, start, end)
			}
		}
		return ''
	}
	return ''
}

// decode_utf16 returns the UTF-16 bytes `start` to `len` of `p` as UTF-8 allocated by `a`.
fn decode_utf16(p &u8, start int, len int, is_big_endian bool, a mem.Allocator) !string {
	if (len - start) % 2 != 0 {
		return error('xml: UTF-16 text has an odd byte count')
	}
	sb := strings.new_builder(len - start, a)
	for pos := start; pos < len; pos += 2 {
		unit := utf16_unit(p, pos, is_big_endian)
		code := u32(unit)
		if unit >= 0xD800 && unit <= 0xDBFF {
			low := if pos + 3 < len { utf16_unit(p, pos + 2, is_big_endian) } else { u32(0) }
			if low < 0xDC00 || low > 0xDFFF {
				sb.free()
				return error('xml: invalid UTF-16 surrogate pair')
			}
			code = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00)
			pos += 2
		} else if unit >= 0xDC00 && unit <= 0xDFFF {
			sb.free()
			return error('xml: invalid UTF-16 surrogate pair')
		}
		sb.write_rune(rune(code))
	}
	text := sb.clone(a)
	sb.free()
	return text
}

fn utf16_unit(p &u8, pos int, is_big_endian bool) u32 {
	if is_big_endian {
		return (u32(p[pos]) << 8) | u32(p[pos + 1])
	}
	return (u32(p[pos + 1]) << 8) | u32(p[pos])
}

fn decode_latin1(text string, a mem.Allocator) string {
	sb := strings.new_builder(int(text.len) + 16, a)
	for i in 0..int(text.len) {
		c := text.str[i]
		if c < 0x80 {
			sb.write_byte(c)
		} else {
			sb.write_rune(rune(c))
		}
	}
	decoded := sb.clone(a)
	sb.free()
	return decoded
}

// check_input checks that all characters of `text` is valid for XML.
// check_input returns `true` if `text` contains any `\r` chars.
fn check_input(text string) !bool {
	p := text.str
	len := int(text.len)
	has_cr := false
	pos := 0
	for pos < len {
		c := p[pos]
		if c >= ` ` && c < 0x80 {
			pos++
			continue
		}
		if c < 0x80 {
			if c == `\r` {
				has_cr = true
			} else if c != `\n` && c != `\t` {
				return location_error('character ${int(c)} is not allowed'@temp, p, pos)
			}
			pos++
			continue
		}
		decoded := text.utf8_rune_at(u32(pos))
		if decoded.len <= 1 {
			return location_error('invalid UTF-8', p, pos)
		}
		if decoded.code == 0xFFFE || decoded.code == 0xFFFF {
			return location_error('character ${decoded.code} is not allowed'@temp, p, pos)
		}
		pos += int(decoded.len)
	}
	return has_cr
}

fn normalize_line_ends(text string, a mem.Allocator) string {
	p := text.str
	len := int(text.len)
	sb := strings.new_builder(len, a)
	start := 0
	for pos := 0; pos < len; pos++ {
		if p[pos] != `\r` {
			continue
		}
		sb.write_ptr(p + start, pos - start)
		sb.write_byte(`\n`)
		if pos + 1 < len && p[pos + 1] == `\n` {
			pos++
		}
		start = pos + 1
	}
	sb.write_ptr(p + start, len - start)
	normalized := sb.clone(a)
	sb.free()
	return normalized
}

fn location_error(msg string, p &u8, pos int) IError {
	line := 1
	column := 1
	for i in 0..pos {
		if p[i] == `\n` {
			line++
			column = 1
		} else if (p[i] & 0xC0) != 0x80 {
			column++
		}
	}
	return IError{
		code:    pos
		message: 'xml: ${msg} at line ${line}, column ${column}'@error
	}
}
