// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import encoding.toml.input
$import encoding.toml.token
$import encoding.toml.util

pub digit_extras :: [7]u32{`_`, `.`, `x`, `o`, `b`, `e`, `E`} // non digit characters allowed in numbers
pub end_of_text :: ~u32(0) // returned by `Scanner.next` and friends at the end of the text

// Scanner contains the state of a scan of a TOML document.
pub struct Scanner {
	config            Config
	text              string // input TOML text
	col               int // current column number (x coordinate)
	line_nr           int = 1 // current line number (y coordinate)
	pos               int // current flat/index position in the `text` field
	header_len        int // number of header bytes found
	is_left_of_assign bool = true // scanner is on the *left* side of an assignment
}

// State is a snapshot of the position of a `Scanner`.
pub struct State {
	col     int // current column number (x coordinate)
	line_nr int = 1 // current line number (y coordinate)
	pos     int // current flat/index position in the `text` field
}

// Config configures a TOML scanner.
pub struct Config {
	input               input.Config
	tokenize_formatting bool = true // generate tokens for `\n`, ` `, `\t`, `\r` etc.
}

// new returns a new heap allocated `Scanner` instance.
pub fn new(config Config, a mem.Allocator) !&Scanner {
	text := config.input.read_input(a)!
	return &Scanner{
		config:     config
		text:       text
		@allocator: a
	}
}

// make_simple returns a `Scanner` value.
pub fn make_simple(config Config, a mem.Allocator) !Scanner {
	text := config.input.read_input(a)!
	return Scanner{
		config: config
		text:   text
	}
}

// make_simple_text returns a `Scanner` value scanning `text`.
pub fn make_simple_text(text string) Scanner {
	return Scanner{
		config: Config{
			input: input.Config{
				text: text
			}
		}
		text:   text
	}
}

// make_simple_file returns a `Scanner` value scanning the file in `path`.
pub fn make_simple_file(path string, a mem.Allocator) !Scanner {
	return make_simple(Config{
		input: input.Config{
			file_path: path
		}
	}, a)
}

fn (s &Scanner) error_near(msg string) string {
	near := s.excerpt(s.pos, 5, context.temp_allocator)
	return '${msg} at ${s.pos} (${s.line_nr},${s.col}) near ...${near}...'@error
}

// scan returns the next token from the input.
pub fn (s &Scanner) scan() !token.Token {
	if s.pos == 0 {
		s.validate_and_skip_headers()!
	}
	for {
		c := s.next()
		byte_c := u8(c)
		if c == end_of_text {
			s.inc_line_number()
			return s.make_token(.eof, '', 1)
		}
		// a view of the character in `s.text`, tokens of single characters are not part of the AST
		ascii := string{
			str: s.text.str + (s.pos - 1)
			len: 1
		}
		if byte_c == u8(0x0) {
			s.reset()
			return error(s.error_near('toml.scanner.Scanner.scan NULL control character `${c.hex()}` is not allowed'@temp))
		}
		is_sign := c == `+` || c == `-`
		peek_1 := s.peek(1)
		peek_2 := s.peek(2)
		is_nan := c == `n` && s.at() == `a` && peek_1 == `n`
		is_inf := !is_nan && c == `i` && s.at() == `n` && peek_1 == `f`
		is_signed_nan := is_sign && s.at() == `n` && peek_1 == `a` && peek_2 == `n`
		is_signed_inf := !is_signed_nan && is_sign && s.at() == `i` && peek_1 == `n` && peek_2 == `f`
		if !s.is_left_of_assign && (is_nan || is_inf || is_signed_nan || is_signed_inf) {
			num := s.extract_nan_or_inf_number()!
			return s.make_token(.number, num, int(num.len))
		}
		is_signed_number := is_sign && u8(s.at()).is_digit() && !u8(s.peek(-1)).is_digit()
		if byte_c.is_digit() || is_signed_number {
			num := s.extract_number()!
			return s.make_token(.number, num, int(num.len))
		}
		if util.is_key_char(byte_c) {
			key := s.extract_key()
			if u8(s.peek(1)) != `=` && (key == 'true' || key == 'false') {
				return s.make_token(.boolean, key, int(key.len))
			}
			return s.make_token(.bare, key, int(key.len))
		}
		if c == ` ` || c == `\t` || c == `\n` || c == `\r` {
			if c == `\n` {
				s.inc_line_number()
			} else if c == `\r` {
				if s.at() != `\n` {
					return error(s.error_near('toml.scanner.Scanner.scan missing newline/linefeed character after "\\r" carriage return'@temp))
				}
			}
			// a whitespace between digits ends the number
			if c == ` ` && u8(s.peek(-1)).is_digit() && u8(s.at()).is_digit() {
				return s.make_token(.whitespace, ascii, 1)
			}
			if s.config.tokenize_formatting {
				kind := token.Kind.whitespace
				if c == `\t` {
					kind = .tab
				} else if c == `\r` {
					kind = .cr
				} else if c == `\n` {
					kind = .nl
				}
				return s.make_token(kind, ascii, 1)
			}
			continue
		}
		if c == `-` {
			return s.make_token(.minus, ascii, 1)
		} else if c == `_` {
			return s.make_token(.underscore, ascii, 1)
		} else if c == `+` {
			return s.make_token(.plus, ascii, 1)
		} else if c == `=` {
			s.is_left_of_assign = false
			return s.make_token(.assign, ascii, 1)
		} else if c == `"` || c == `'` {
			ident_string := s.extract_string()!
			return s.make_token(.quoted, ident_string, int(ident_string.len))
		} else if c == `#` {
			hash := s.ignore_line()
			return s.make_token(.hash, hash, int(hash.len) + 1)
		} else if c == `{` {
			return s.make_token(.lcbr, ascii, 1)
		} else if c == `}` {
			return s.make_token(.rcbr, ascii, 1)
		} else if c == `[` {
			return s.make_token(.lsbr, ascii, 1)
		} else if c == `]` {
			return s.make_token(.rsbr, ascii, 1)
		} else if c == `:` {
			return s.make_token(.colon, ascii, 1)
		} else if c == `,` {
			return s.make_token(.comma, ascii, 1)
		} else if c == `.` {
			return s.make_token(.period, ascii, 1)
		}
		return error(s.error_near('toml.scanner.Scanner.scan could not scan character `${ascii}` / ${c}'@temp))
	}
	return s.make_token(.unknown, '', 0)
}

// free frees the text of the scanner.
pub fn (s &Scanner) free(a mem.Allocator) {
	s.text.free(a)
}

// remaining returns how many characters remain in the text input.
@[inline]
pub fn (s &Scanner) remaining() int {
	return int(s.text.len) - s.pos
}

// next returns the next character code from the input text, or `end_of_text`.
@[inline]
pub fn (s &Scanner) next() u32 {
	if s.pos < int(s.text.len) {
		opos := s.pos
		s.pos++
		s.col++
		return u32(s.text[opos])
	}
	return end_of_text
}

// skip skips one character ahead.
@[inline]
pub fn (s &Scanner) skip() {
	if s.pos + 1 < int(s.text.len) {
		s.pos++
		s.col++
	}
}

// skip_n skips ahead `n` characters, at most to the end of the text.
@[inline]
pub fn (s &Scanner) skip_n(n int) {
	s.pos += n
	if s.pos > int(s.text.len) {
		s.pos = int(s.text.len)
	}
	s.col = s.pos
}

// at returns the *current* character code from the input text, or `end_of_text`.
@[inline]
pub fn (s &Scanner) at() u32 {
	if s.pos < int(s.text.len) {
		return u32(s.text[s.pos])
	}
	return end_of_text
}

fn (s &Scanner) at_crlf() bool {
	return s.at() == `\r` && s.peek(1) == `\n`
}

// peek returns the character code `n` characters from the current position, or `end_of_text`.
@[inline]
pub fn (s &Scanner) peek(n int) u32 {
	if s.pos + n < int(s.text.len) {
		// allow peeking back - needed for spaces between date and time
		if n - 1 < 0 && s.pos + n - 1 >= 0 {
			return u32(s.text[s.pos + n - 1])
		}
		return u32(s.text[s.pos + n])
	}
	return end_of_text
}

// reset resets the internal state of the scanner.
pub fn (s &Scanner) reset() {
	s.pos = 0
	s.col = 0
	s.line_nr = 1
	s.header_len = 0
}

@[inline]
fn (s &Scanner) make_token(kind token.Kind, lit string, len int) token.Token {
	col := s.col - len + 1
	if s.line_nr == 1 {
		col -= s.header_len
	}
	return token.Token{
		kind:    kind
		lit:     lit
		col:     if col < 1 { 1 } else { col }
		line_nr: s.line_nr + 1
		pos:     s.pos - s.header_len - len + 1
		len:     len
	}
}

fn (s &Scanner) ignore_line() string {
	start := s.pos
	for c := s.at(); c != end_of_text && c != `\n`; c = s.at() {
		if s.at_crlf() {
			break
		}
		s.next()
	}
	return s.text.substr(start, s.pos)
}

@[inline]
fn (s &Scanner) inc_line_number() {
	s.col = 0
	s.line_nr++
	s.is_left_of_assign = true
}

fn (s &Scanner) extract_key() string {
	s.pos--
	s.col--
	start := s.pos
	for s.pos < int(s.text.len) {
		c := u8(s.at())
		if !(util.is_key_char(c) || c.is_digit() || c == `_` || c == `-`) {
			break
		}
		s.pos++
		s.col++
	}
	return s.text.substr(start, s.pos)
}

fn (s &Scanner) error_string(msg string, start int) string {
	near := s.excerpt(s.pos, 5, context.temp_allocator)
	at := u8(s.at()).ascii_str()
	return '${msg} started at ${start} (${s.line_nr},${s.col}) "${at}" near ...${near}...'@error
}

fn (s &Scanner) extract_string() !string {
	s.pos--
	s.col--
	quote := u8(s.at())
	start := s.pos
	if s.peek(1) == quote && s.peek(2) == quote {
		return s.extract_multiline_string()
	}
	lit := strings.new_builder(32, context.temp_allocator)
	lit.write_u8(quote)
	for {
		s.pos++
		s.col++
		if s.pos >= int(s.text.len) {
			return error(s.error_string('toml.scanner.Scanner.extract_string unfinished single-line string literal `${quote.ascii_str()}`'@temp, start))
		}
		c := u8(s.at())
		if c == u8(92) {
			esc := s.handle_escapes(quote, false)
			lit.write_string(esc.lit)
			if esc.lit.contains_u8(`\n`) {
				return error(s.error_string('toml.scanner.Scanner.extract_string unfinished single-line string literal `${quote.ascii_str()}`'@temp, start))
			}
			if esc.skip > 0 {
				s.pos += esc.skip
				s.col += esc.skip
				continue
			}
		}
		if util.is_illegal_ascii_control_character(c) {
			return error(s.error_string('toml.scanner.Scanner.extract_string control character `${c.hex()}` is not allowed'@temp, start))
		}
		if c == quote {
			s.pos++
			s.col++
			lit.write_u8(quote)
			return lit.clone(context.@allocator)
		}
		lit.write_u8(c)
	}
	return lit.clone(context.@allocator)
}

fn (s &Scanner) extract_multiline_string() !string {
	quote := u8(s.at())
	start := s.pos
	lit := strings.new_builder(64, context.temp_allocator)
	lit.write_u8(quote)
	lit.write_u8(quote)
	lit.write_u8(quote)
	s.pos += 2
	s.col += 2
	for {
		s.pos++
		s.col++
		if s.pos >= int(s.text.len) {
			return error(s.error_string('toml.scanner.Scanner.extract_multiline_string unfinished multi-line string literal (${quote.ascii_str()}${quote.ascii_str()}${quote.ascii_str()})'@temp, start))
		}
		c := u8(s.at())
		if c == `\r` && s.peek(1) == `\n` {
			continue
		}
		if c == `\n` {
			s.inc_line_number()
			lit.write_u8(c)
			continue
		}
		if c == u8(92) {
			esc := s.handle_escapes(quote, true)
			lit.write_string(esc.lit)
			if esc.skip > 0 {
				s.pos += esc.skip
				s.col += esc.skip
				continue
			}
		}
		if util.is_illegal_ascii_control_character(c) {
			return error(s.error_string('toml.scanner.Scanner.extract_multiline_string control character `${c.hex()}` is not allowed'@temp, start))
		}
		if c == quote {
			if s.peek(1) == quote && s.peek(2) == quote {
				if s.peek(3) == end_of_text || s.peek(3) != u32(quote) {
					s.pos += 3
					s.col += 3
					lit.write_u8(quote)
					lit.write_u8(quote)
					lit.write_u8(quote)
					return lit.clone(context.@allocator)
				}
			}
		}
		lit.write_u8(c)
	}
	return lit.clone(context.@allocator)
}

struct Escape {
	lit  string
	skip int
}

fn (s &Scanner) handle_escapes(quote u8, is_multiline bool) Escape {
	c := u8(s.at())
	is_literal_string := quote == `'`
	if !is_literal_string {
		if s.peek(1) == `u` && u8(s.peek(2)).is_hex_digit() && u8(s.peek(3)).is_hex_digit() && u8(s.peek(4)).is_hex_digit()
			&& u8(s.peek(5)).is_hex_digit() {
			return Escape{
				lit:  s.text.substr(s.pos, s.pos + 6)
				skip: 5
			}
		} else if s.peek(1) == u32(quote) {
			if (!is_multiline && s.peek(2) == `\n`)
				|| (is_multiline && s.peek(2) == u32(quote) && s.peek(3) == u32(quote) && s.peek(4) == `\n`) {
				return Escape{}
			}
			return Escape{
				lit:  '${c.ascii_str()}${quote.ascii_str()}'
				skip: 1
			}
		}
	}
	if is_literal_string {
		if s.peek(1) == u32(quote) {
			return Escape{}
		}
	}
	return Escape{
		lit:  '${c.ascii_str()}${u8(s.peek(1)).ascii_str()}'
		skip: 1
	}
}

fn (s &Scanner) extract_number() !string {
	s.pos--
	s.col--
	start := s.pos
	c := s.at()
	if !(u8(c).is_digit() || c == `+` || c == `-`) {
		near := s.excerpt(s.pos, 10, context.temp_allocator)
		return error('toml.scanner.Scanner.extract_number ${u8(c).ascii_str()} is not a number at ${near}'@error)
	}
	s.pos++
	s.col++
	for s.pos < int(s.text.len) {
		c = s.at()
		// handle floating point notation
		float_precision := 0
		if c == `.` {
			i := 1
			for c_ := s.peek(i); c_ != end_of_text && c_ != `\n`; c_ = s.peek(i) {
				if !u8(c_).is_digit() && c_ != `,` {
					float_precision = 0
					break
				}
				float_precision++
				i++
			}
		}
		s.pos += float_precision
		s.col += float_precision
		// handle exponent notation
		if (c == `e` || c == `E`) && (s.peek(1) == `+` || s.peek(1) == `-`) && u8(s.peek(2)).is_digit() {
			s.pos += 2
			s.col += 2
		}
		c = s.at()
		if !(u8(c).is_hex_digit() || c in digit_extras) || (c == `.` && s.is_left_of_assign) {
			break
		}
		s.pos++
		s.col++
	}
	return s.text.substr(start, s.pos)
}

fn (s &Scanner) extract_nan_or_inf_number() !string {
	s.pos--
	s.col--
	start := s.pos
	c := s.at()
	if c != `+` && c != `-` && c != `n` && c != `i` {
		near := s.excerpt(s.pos, 10, context.temp_allocator)
		return error('toml.scanner.Scanner.extract_nan_or_inf_number ${u8(c).ascii_str()} is not a number at ${near}'@error)
	}
	s.pos++
	s.col++
	for s.pos < int(s.text.len) {
		c = s.at()
		if c != `n` && c != `a` && c != `i` && c != `f` {
			break
		}
		s.pos++
		s.col++
	}
	return s.text.substr(start, s.pos)
}

// excerpt returns a string excerpt of the input text centered at `pos`, `margin` characters to each side.
pub fn (s &Scanner) excerpt(pos int, margin int, a mem.Allocator) string {
	start := if pos > 0 && pos >= margin { pos - margin } else { 0 }
	end := if pos + margin < int(s.text.len) { pos + margin } else { int(s.text.len) }
	part := s.text.substr(start, end, context.temp_allocator)
	return part.replace('\n', r'\n', a)
}

// state returns a read-only view of the scanner's internal state.
pub fn (s &Scanner) state() State {
	return State{
		col:     s.col
		line_nr: s.line_nr
		pos:     s.pos
	}
}

fn (s &Scanner) validate_and_skip_headers() ! {
	// UTF-16 / UTF-32 headers (BE/LE)
	s.check_utf16_or_32_bom()!
	// NICE-TO-HAVE: ... the scanner could be extended to handle UTF-16 / UTF-32
	// skip optional UTF-8 header
	if s.at() == 0xEF && s.peek(1) == 0xBB && s.peek(2) == 0xBF {
		s.header_len = 3
		s.skip_n(s.header_len)
	}
	// a UTF-16 / UTF-32 header may follow the UTF-8 header
	s.check_utf16_or_32_bom()!
}

fn (s &Scanner) check_utf16_or_32_bom() ! {
	if (s.at() == 0xFF && s.peek(1) == 0xFE && s.peek(2) == 0x00 && s.peek(3) == 0x00)
		|| (s.at() == 0x00 && s.peek(1) == 0x00 && s.peek(2) == 0xFE && s.peek(3) == 0xFF) {
		s.header_len = 4
		s.skip_n(s.header_len)
		return error(s.error_near('toml.scanner.Scanner.check_utf16_or_32_bom UTF-32 is not a valid TOML encoding'@temp))
	}
	if (s.at() == 0xFE && s.peek(1) == 0xFF) || (s.at() == 0xFF && s.peek(1) == 0xFE) {
		s.header_len = 2
		s.skip_n(s.header_len)
		return error(s.error_near('toml.scanner.Scanner.check_utf16_or_32_bom UTF-16 is not a valid TOML encoding'@temp))
	}
}
