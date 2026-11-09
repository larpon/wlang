// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strconv
$import strings
$import time
$import encoding.utf8
$import encoding.toml.ast
$import encoding.toml.token
$import encoding.toml.scanner
$import encoding.toml.util

pub allowed_basic_escape_chars :: [9]u32{`u`, `U`, `b`, `t`, `n`, `f`, `r`, `"`, `\\`} // characters allowed after `\` in basic strings
c_utf8_max :: 0x10FFFF // highest Unicode code point
c_f64_max :: 1.7976931348623157e308 // largest finite `f64`
c_number_repeat_restricted :: [5]u32{`_`, `.`, `b`, `o`, `x`} // characters that can not repeat in numbers
c_zero_literals :: [10]string{'0', '0.0', '+0', '-0', '+0.0', '-0.0', '0e0', '+0e0', '-0e0', '0e00'} // valid zero number literals

// toml_parse_time parses the TOML date, time or date-time `s` as an RFC 3339 date-time.
fn toml_parse_time(s string) !time.Time {
	if s.len > u32(3) && s[2] == `:` {
		// only time, no date
		return time.parse_rfc3339('0001-01-01T${s}'@temp)
	}
	if s.len == u32(10) {
		// only date, no time
		return time.parse_rfc3339('${s}T00:00:00Z'@temp)
	}
	return time.parse_rfc3339(s)
}

// Checker checks a tree of TOML `ast.Value`s for RFC 3339 and TOML compliance.
pub struct Checker {
	scanner &scanner.Scanner
}

// check checks the `ast.Value` `n` and all values in it.
pub fn (c &Checker) check(n &ast.Value) ! {
	match n.kind {
		.table {
			for _, val in n.table.values {
				c.check(&val)!
			}
		}
		.array {
			for val in n.array.values {
				c.check(&val)!
			}
		}
		.bool {
			c.check_boolean(ast.Bool{text: n.text, pos: n.pos})!
		}
		.number {
			c.check_number(ast.make_number(n))!
		}
		.quoted {
			c.check_quoted(ast.Quoted{
				text:         n.text
				pos:          n.pos
				is_multiline: n.is_multiline
				quote:        n.quote
			})!
		}
		.date_time {
			c.check_date_time(ast.DateTime{text: n.text, pos: n.pos})!
		}
		.date {
			c.check_date(ast.Date{text: n.text, pos: n.pos})!
		}
		.time {
			c.check_time(ast.Time{text: n.text, pos: n.pos})!
		}
		.null {}
	}
}

fn (c &Checker) excerpt(tp token.Pos) string {
	return c.scanner.excerpt(tp.pos, 10, context.temp_allocator)
}

fn is_hex_bin_oct_prefixed(hbo string) bool {
	return hbo.len > u32(2) && (hbo.starts_with('0x') || hbo.starts_with('0o') || hbo.starts_with('0b'))
}

// is_zero_with_exponent returns `true` if `lit` is a zero with an exponent like `0e2`.
fn is_zero_with_exponent(lit string) bool {
	return lit.len > u32(1) && lit[0] == `0` && (lit[1] == `e` || lit[1] == `E`)
}

fn has_repeating(str string) bool {
	for i in 0..int(str.len) - 1 {
		if u32(str[i]) in c_number_repeat_restricted && str[i] == str[i + 1] {
			return true
		}
	}
	return false
}

fn number_error(lit string, msg string, excerpt string) string {
	return 'toml.checker.Checker.check_number numbers like "${lit}" ${msg} in ...${excerpt}...'@error
}

// check_number checks if `num` is a valid TOML number.
pub fn (c &Checker) check_number(num ast.Number) ! {
	lit := num.text
	lit_lower_case := lit.to_lower(context.temp_allocator)
	if lit in c_zero_literals {
		return
	}
	excerpt := c.excerpt(num.pos)
	if lit.contains('_') {
		if lit.starts_with('_') || lit.ends_with('_') {
			return error(number_error(lit, 'can not start or end with `_`', excerpt))
		}
		if lit.contains('__') {
			return error(number_error(lit, 'can not have more than one underscore (`_`)', excerpt))
		}
	}
	hex_bin_oct := is_hex_bin_oct_prefixed(lit)
	is_hex := false
	before_exponent := lit_lower_case.all_before('e', context.temp_allocator)
	is_float := before_exponent.contains('.')
	has_exponent_notation := lit_lower_case.contains('e')
	float_decimal_index := lit.index('.') or { -1 }
	is_sign_prefixed := lit[0] == `+` || lit[0] == `-`
	lit_sans_sign := lit
	if is_sign_prefixed {
		lit_sans_sign = lit.substr(1, int(lit.len), context.temp_allocator)
		hex_bin_oct = is_hex_bin_oct_prefixed(lit_sans_sign)
		if hex_bin_oct {
			return error(number_error(lit, '(hex, octal and binary) can not start with `${lit[0].ascii_str()}`'@temp, excerpt))
		}
		if lit.len > u32(1) && lit_sans_sign.starts_with('0') && !lit_sans_sign.starts_with('0.')
			&& !is_zero_with_exponent(lit_sans_sign) {
			return error(number_error(lit, 'can not start with `${lit_sans_sign[0].ascii_str()}`'@temp, excerpt))
		}
	} else {
		if !hex_bin_oct {
			if !is_float && lit[0] == `0` && !is_zero_with_exponent(lit) {
				if lit[1] == `B` || lit[1] == `O` || lit[1] == `X` {
					return error(number_error(lit, 'only lowercase notation', excerpt))
				}
				return error(number_error(lit, 'can not start with a zero', excerpt))
			}
			if is_float && lit[0] == `0` && float_decimal_index > 1 {
				return error(number_error(lit, 'can not start with a zero', excerpt))
			}
		}
	}
	if has_repeating(lit) {
		return error(number_error(lit, 'can not have ${scanner.digit_extras} as repeating characters'@temp, excerpt))
	}
	if hex_bin_oct {
		is_bin := lit_sans_sign.starts_with('0b')
		is_oct := lit_sans_sign.starts_with('0o')
		is_hex = lit_sans_sign.starts_with('0x')
		digits := lit_sans_sign.substr(2, int(lit_sans_sign.len), context.temp_allocator)
		if digits.starts_with('_') || digits.ends_with('_') {
			return error(number_error(lit, 'can not start or end with `_`', excerpt))
		}
		if is_bin {
			if !is_valid_digits(digits, 2) {
				return error('toml.checker.Checker.check_number "${lit}" is not a valid binary number in ...${excerpt}...'@error)
			}
		} else if is_oct {
			if !is_valid_digits(digits, 8) {
				return error('toml.checker.Checker.check_number "${lit}" is not a valid octal number in ...${excerpt}...'@error)
			}
		} else {
			if !is_valid_digits(digits, 16) {
				return error('toml.checker.Checker.check_number "${lit}" is not a valid hexadecimal number in ...${excerpt}...'@error)
			}
		}
	}
	if has_exponent_notation {
		after_exponent := lit_lower_case.all_after('e', context.temp_allocator)
		if after_exponent.starts_with('_') || before_exponent.ends_with('_') {
			return error(number_error(lit, '(exponent) can not start nor end with an underscore', excerpt))
		}
		if after_exponent.contains('.') {
			return error(number_error(lit, '(with exponent) can not have a decimal point', excerpt))
		}
		if !is_hex && lit_lower_case.count('e') > 1 {
			return error(number_error(lit, '(with exponent) can only have one exponent', excerpt))
		}
	}
	if is_float {
		if lit.count('.') > 1 {
			return error(number_error(lit, '(float) can only have one decimal point', excerpt))
		}
		last := lit[lit.len - u32(1)]
		if u32(last) in scanner.digit_extras {
			return error(number_error(lit, '(float) can not end with `${last.ascii_str()}`'@temp, excerpt))
		}
		if lit.contains('_.') || lit.contains('._') {
			return error(number_error(lit, '(float) can not have underscores before or after the decimal point', excerpt))
		}
		if lit_lower_case.contains('e.') || lit.contains('.e') {
			return error(number_error(lit, '(float) can not have decimal points on either side of the exponent notation', excerpt))
		}
		for i in 0..int(lit.len) {
			r := lit[i]
			if !(r.is_digit() || r == `.` || r == `e` || r == `E` || r == `-` || r == `+` || r == `_`) {
				return error(number_error(lit, '(float) can not contain `${r.ascii_str()}`'@temp, excerpt))
			}
		}
	} else {
		if lit.len > u32(1) && lit.starts_with('0') && lit[1] != `b` && lit[1] != `o` && lit[1] != `x`
			&& !is_zero_with_exponent(lit) {
			return error(number_error(lit, 'can not start with `${lit[0].ascii_str()}`'@temp, excerpt))
		}
	}
	if lit_sans_sign == 'inf' || lit_sans_sign == 'nan' {
		return
	}
	if is_float || (has_exponent_notation && !is_hex) {
		value := num.f64()
		if value > c_f64_max || value < -c_f64_max {
			return error(number_error(lit, '(float) can not be represented as a 64-bit float', excerpt))
		}
	} else if !is_valid_i64(lit_sans_sign, is_sign_prefixed && lit[0] == `-`) {
		return error(number_error(lit, '(integer) can not be represented as a 64-bit signed integer', excerpt))
	}
}

// is_valid_i64 returns `true` if the unsigned integer literal `lit` fits in an `i64`.
fn is_valid_i64(lit string, is_negative bool) bool {
	base := 10
	start := 0
	if lit.starts_with('0x') || lit.starts_with('0o') || lit.starts_with('0b') {
		base = match lit[1] {
			`x` { 16 }
			`o` { 8 }
			else { 2 }
		}
		start = 2
	}
	digits := strings.new_builder(int(lit.len) + 1, context.temp_allocator)
	if is_negative {
		digits.write_u8(`-`)
	}
	for i in start..int(lit.len) {
		if lit[i] != `_` {
			digits.write_u8(lit[i])
		}
	}
	strconv.common_parse_int(digits.str_view(), base, 64, true, true) or { return false }
	return true
}

// is_valid_digits returns `true` if `num` contains only digits of `base` (2, 8 or 16) and `_`.
fn is_valid_digits(num string, base int) bool {
	for i in 0..int(num.len) {
		ch := num[i]
		if ch == `_` {
			continue
		}
		is_valid := match base {
			2 { ch == `0` || ch == `1` }
			8 { ch >= `0` && ch <= `7` }
			else { ch.is_hex_digit() }
		}
		if !is_valid {
			return false
		}
	}
	return true
}

// check_boolean checks if `b` is a valid TOML boolean.
pub fn (c &Checker) check_boolean(b ast.Bool) ! {
	lit := b.text
	if lit == 'true' || lit == 'false' {
		return
	}
	return error('toml.checker.Checker.check_boolean boolean values like "${lit}" can only be `true` or `false` literals, not `${lit}` in ...${c.excerpt(b.pos)}...'@error)
}

// check_date_time checks if `dt` is a valid RFC 3339 date-time.
pub fn (c &Checker) check_date_time(dt ast.DateTime) ! {
	lit := dt.text
	lit_lower := lit.to_lower(context.temp_allocator)
	if !lit_lower.contains_any(' _t') {
		return error('toml.checker.Checker.check_date_time "${lit}" is not a valid RFC 3339 Date-Time format string in ...${c.excerpt(dt.pos)}...'@error)
	}
	separator := if lit.contains(' ') {
		' '
	} else if lit.contains('_') {
		'_'
	} else if lit.contains('T') {
		'T'
	} else {
		't'
	}
	split := lit.split(separator, context.temp_allocator)
	if split.len != 2 {
		return error('toml.checker.Checker.check_date_time "${lit}" contains too many date/time separators in ...${c.excerpt(dt.pos)}...'@error)
	}
	c.check_date(ast.Date{
		text: split[0]
		pos:  token.Pos{
			len:     int(split[0].len)
			line_nr: dt.pos.line_nr
			pos:     dt.pos.pos
			col:     dt.pos.col
		}
	})!
	c.check_time(ast.Time{
		text: split[1]
		pos:  token.Pos{
			len:     int(split[1].len)
			line_nr: dt.pos.line_nr
			pos:     dt.pos.pos + int(split[0].len)
			col:     dt.pos.col + int(split[0].len)
		}
	})!

	// a local date-time is checked as UTC
	has_time_offset := false
	for i in 19..int(lit.len) {
		if lit[i] == `-` || lit[i] == `+` || lit[i] == `Z` || lit[i] == `z` {
			has_time_offset = true
			break
		}
	}
	lit_with_offset := if has_time_offset { lit } else { '${lit}Z'@temp }
	toml_parse_time(lit_with_offset) or {
		return error('toml.checker.Checker.check_date_time "${lit}" is not a valid RFC 3339 Date-Time format string "${err.msg()}". In ...${c.excerpt(dt.pos)}...'@error)
	}
}

// check_date checks if `date` is a valid RFC 3339 date.
pub fn (c &Checker) check_date(date ast.Date) ! {
	lit := date.text
	parts := lit.split('-', context.temp_allocator)
	if parts.len != 3 {
		return error('toml.checker.Checker.check_date "${lit}" is not a valid RFC 3339 Date format string in ...${c.excerpt(date.pos)}...'@error)
	}
	if parts[0].len != u32(4) {
		return error('toml.checker.Checker.check_date "${lit}" does not have a valid RFC 3339 year indication in ...${c.excerpt(date.pos)}...'@error)
	}
	if parts[1].len != u32(2) {
		return error('toml.checker.Checker.check_date "${lit}" does not have a valid RFC 3339 month indication in ...${c.excerpt(date.pos)}...'@error)
	}
	if parts[2].len != u32(2) {
		return error('toml.checker.Checker.check_date "${lit}" does not have a valid RFC 3339 day indication in ...${c.excerpt(date.pos)}...'@error)
	}
	toml_parse_time(lit) or {
		return error('toml.checker.Checker.check_date "${lit}" is not a valid RFC 3339 Date format string "${err.msg()}". In ...${c.excerpt(date.pos)}...'@error)
	}
}

// check_time checks if `t` is a valid RFC 3339 time.
pub fn (c &Checker) check_time(t ast.Time) ! {
	lit := t.text
	offset_splitter := if lit.contains('+') { '+' } else { '-' }
	parts := lit.split(offset_splitter, context.temp_allocator)
	hhmmss := parts[0].all_before('.', context.temp_allocator)
	check_length := u32(8)
	if hhmmss.ends_with('Z') || hhmmss.ends_with('z') {
		check_length++
	}
	if hhmmss.len != check_length {
		if !hhmmss.starts_with('0') {
			return error('toml.checker.Checker.check_time "${lit}" must be zero prefixed in ...${c.excerpt(t.pos)}...'@error)
		}
		return error('toml.checker.Checker.check_time "${lit}" is not a valid RFC 3339 Time format string in ...${c.excerpt(t.pos)}...'@error)
	}
	if parts.len > 1 {
		offset_parts := parts[1].split(':', context.temp_allocator)
		if offset_parts.len != 2 {
			return error('toml.checker.Checker.check_time "${parts[1]}" is not a valid RFC 3339 time offset specifier in ...${c.excerpt(t.pos)}...'@error)
		}
		offset_hour := offset_parts[0].int()
		if offset_hour < 0 || offset_hour > 24 {
			return error('toml.checker.Checker.check_time "${offset_hour}" hour specifier in "${parts[1]}" should be between 00 and 24 in ...${c.excerpt(t.pos)}...'@error)
		}
		offset_minute := offset_parts[1].int()
		if offset_minute < 0 || offset_minute > 59 {
			return error('toml.checker.Checker.check_time "${offset_minute}" second specifier in "${parts[1]}" should be between 00 and 59 in ...${c.excerpt(t.pos)}...'@error)
		}
	}
	// a local time is checked as UTC
	has_time_offset := false
	for i in 8..int(parts[0].len) {
		ch := parts[0][i]
		if ch == `-` || ch == `+` || ch == `Z` || ch == `z` {
			has_time_offset = true
			break
		}
	}
	part_with_offset := if has_time_offset { parts[0] } else { '${parts[0]}Z'@temp }
	toml_parse_time(part_with_offset) or {
		return error('toml.checker.Checker.check_time "${lit}" is not a valid RFC 3339 Time format string "${err.msg()}". In ...${c.excerpt(t.pos)}...'@error)
	}
}

// check_quoted checks if `q` is a valid quoted string.
pub fn (c &Checker) check_quoted(q ast.Quoted) ! {
	lit := q.text
	quote := q.quote.ascii_str()
	triple_quote := '${quote}${quote}${quote}'@temp
	if q.is_multiline && lit.ends_with(triple_quote) && !lit.ends_with('\\${triple_quote}'@temp) {
		return error('toml.checker.Checker.check_quoted string values like "${lit}" has unbalanced quote literals `${quote}` in ...${c.excerpt(q.pos)}...'@error)
	}
	c.check_quoted_escapes(q)!
	c.check_utf8_validity(q)!
}

// check_quoted_escapes checks the escape sequences of `q`.
// Allowed escapes: \b \t \n \f \r \" \\ \uXXXX \UXXXXXXXX
fn (c &Checker) check_quoted_escapes(q ast.Quoted) ! {
	s := scanner.make_simple_text(q.text)
	is_basic := q.quote == `"`
	contains_newlines := q.text.contains('\n')
	for {
		ch := s.next()
		if ch == scanner.end_of_text {
			break
		}
		if ch != `\\` {
			continue
		}
		next_ch := u8(s.at())
		if next_ch == `\\` {
			s.next()
			continue
		}
		escape := '\\${next_ch.ascii_str()}'@temp
		if is_basic {
			if q.is_multiline {
				if next_ch == ` ` {
					if !contains_newlines {
						st := s.state()
						return error('toml.checker.Checker.check_quoted_escapes can not escape whitespaces in multi-line strings (`\\ `) at `${escape}` (${st.line_nr},${st.col}) in ...${c.excerpt(q.pos)}...'@error)
					}
					// only whitespace is allowed up to the newline
					for {
						ch_ := s.next()
						if ch_ == `\n` {
							break
						}
						if !(ch_ == ` ` || ch_ == `\t`) {
							st := s.state()
							return error('toml.checker.Checker.check_quoted_escapes invalid character `${u8(ch_).ascii_str()}` after `${escape}` at (${st.line_nr},${st.col}) in ...${c.excerpt(q.pos)}...'@error)
						}
					}
				}
				if next_ch == `\t` || next_ch == `\r` || next_ch == `\n` || next_ch == ` ` {
					s.next()
					continue
				}
			}
			if u32(next_ch) !in allowed_basic_escape_chars {
				st := s.state()
				return error('toml.checker.Checker.check_quoted_escapes unknown basic string escape character `${next_ch.ascii_str()}` in `${escape}` (${st.line_nr},${st.col}) in ...${c.excerpt(q.pos)}...'@error)
			}
		}
		if is_basic && (next_ch == `u` || next_ch == `U`) {
			pos := s.state().pos
			end := if s.remaining() >= 10 { pos + 11 } else { int(s.text.len) }
			c.check_unicode_escape(s.text.substr(pos, end, context.temp_allocator)) or {
				st := s.state()
				msg := err.msg().capitalize(context.temp_allocator)
				return error('toml.checker.Checker.check_quoted_escapes escaped Unicode is invalid. ${msg} (${st.line_nr},${st.col}) in ...${c.excerpt(q.pos)}...'@error)
			}
		}
	}
}

// check_utf8_validity checks that `q` is valid UTF-8.
fn (c &Checker) check_utf8_validity(q ast.Quoted) ! {
	if !utf8.validate_str(q.text) {
		return error('toml.checker.Checker.check_utf8_validity the string value "${q.text}" is not valid UTF-8 in ...${c.excerpt(q.pos)}...'@error)
	}
}

// validate_utf8_codepoint_string checks that the hexadecimal `str` is a valid Unicode scalar value.
fn validate_utf8_codepoint_string(str string) ! {
	int_val := strconv.common_parse_int(str, 16, 64, true, true) or { i64(-1) }
	if int_val > c_utf8_max || int_val < 0 {
		return error('Unicode code point `${str}` is outside the valid Unicode scalar value ranges.'@error)
	}
	// check if the Unicode value is actually in the valid Unicode scalar value ranges
	if !((int_val >= 0x0000 && int_val <= 0xD7FF) || (int_val >= 0xE000 && int_val <= 0x10FFFF)) {
		return error('Unicode code point `${str}` is not a valid Unicode scalar value.'@error)
	}
	if !utf8.validate(str.str, int(str.len)) {
		return error('Unicode code point `${str}` is not a valid UTF-8 code point.'@error)
	}
}

// check_unicode_escape checks that `esc_unicode` (`uXXXX` or `UXXXXXXXX`) is a valid Unicode escape.
fn (c &Checker) check_unicode_escape(esc_unicode string) ! {
	if esc_unicode.len < u32(5) || !(esc_unicode[0] == `u` || esc_unicode[0] == `U`) {
		return error('`${esc_unicode}` is not a valid escaped Unicode sequence.'@error)
	}
	hex_digits_len := if esc_unicode[0] == `U` { 8 } else { 4 }
	if int(esc_unicode.len) - 1 < hex_digits_len {
		return error('Unicode escape sequence `${esc_unicode}` should be at least ${hex_digits_len} in length.'@error)
	}
	sequence := esc_unicode.substr(1, 1 + hex_digits_len, context.temp_allocator)
	validate_utf8_codepoint_string(sequence.to_upper(context.temp_allocator))!
}

// check_comment checks that `comment` contains no illegal characters and is valid UTF-8.
pub fn (c &Checker) check_comment(comment ast.Comment) ! {
	lit := comment.text
	s := scanner.make_simple_text(lit)
	for {
		ch := s.next()
		if ch == scanner.end_of_text {
			break
		}
		ch_byte := u8(ch)
		if ch_byte == 0x0D {
			st := s.state()
			return error('toml.checker.Checker.check_comment carriage return character `${ch_byte.hex()}` is not allowed in comments (${st.line_nr},${st.col}).'@error)
		}
		if util.is_illegal_ascii_control_character(ch_byte) {
			st := s.state()
			near := s.excerpt(st.pos, 10, context.temp_allocator)
			return error('toml.checker.Checker.check_comment control character `${ch_byte.hex()}` is not allowed (${st.line_nr},${st.col}) near ...${near}...'@error)
		}
	}
	if !utf8.validate_str(lit) {
		return error('toml.checker.Checker.check_comment comment "${lit}" is not valid UTF-8 in ...${c.excerpt(comment.pos)}...'@error)
	}
}
