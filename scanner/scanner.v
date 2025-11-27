module scanner

import w
import w.util
import w.token

$if time_scanner ? {
	import time
}

pub fn make(config Config) Scanner {
	return Scanner{
		config: config
		buffer: config.source.bytes()
	}
}

@[params]
pub struct Config {
pub:
	source string
	file   string
}

pub struct Scanner {
mut:
	index  int = -1
	col    int
	line   int = 1
	lexeme string
pub:
	config Config
	buffer []u8
pub mut:
	errors []w.WError
}

pub fn (mut s Scanner) error(msg string, pos w.Pos) {
	mut text := msg
	if s.buffer.len > 0 {
		// TODO: yuk-sauce but good enough for now
		source := s.buffer
		// pos := error_config.pos
		// NOTE: pos.index == start of token
		mut index_of_eol_above := util.index(source, `\n`, pos.index, -1)
		if index_of_eol_above < 0 {
			index_of_eol_above = 0
		}
		mut index_of_start_above := util.index(source, `\n`, index_of_eol_above, -1) - 1
		excerpt_before := source#[index_of_start_above..index_of_eol_above].clone()

		mut index_of_eol := util.index(source, `\n`, pos.index, 1)
		if index_of_eol < 0 {
			index_of_eol = source.len
		}
		excerpt_mid := source#[index_of_eol_above..index_of_eol].clone()

		mut index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
		excerpt_after := source#[index_of_eol..index_of_eol_below].clone()
		mut excerpt := ''
		if excerpt_before.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_before.data) }
		}
		if excerpt_mid.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_mid.data) }
			excerpt_underline := ' '.repeat(pos.index - index_of_eol_above) + '~'.repeat(pos.len)
			excerpt += '\n' + excerpt_underline
		}
		if excerpt_after.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_after.data) }
		}
		text += '\n' + excerpt
	}

	s.errors << w.WError{
		text:     text
		location: w.Location{
			path: if s.config.file != '' { s.config.file } else { '<memory>' }
			pos:  pos
		}
	}
}

pub fn (s &Scanner) pos() w.Pos {
	return w.Pos{
		index: s.index
		line:  s.line
		len:   1
		col:   s.col
	}
}

pub fn (s &Scanner) done() bool {
	return s.index >= s.buffer.len
}

pub fn (mut s Scanner) scan_all() []token.Token {
	$if time_scanner ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> scanned in ${sw.elapsed().debug()}') }
	}
	mut tokens := []token.Token{}
	for !s.done() {
		tokens << s.scan()
	}
	return tokens
}

// next forwards the scanner by 1 character and returns current character.
pub fn (mut s Scanner) next() u8 {
	s.index++
	s.col++
	return s.cur()
}

// match returns `true` if `ch_in` matches `ch_expect`, `false` otherwise.
// if `true` is returned the scanner also forwards to the next character.
pub fn (mut s Scanner) match(ch u8, ch_expect u8) bool {
	if ch == ch_expect {
		s.next()
		return true
	}
	return false
}

// cur returns the character currently scanned.
pub fn (s &Scanner) cur() u8 {
	return s.buffer[s.index] or { `\0` }
}

pub fn (s &Scanner) peek(n i8) u8 {
	return s.buffer[s.index + n] or { `\0` }
}

pub fn (mut s Scanner) scan() token.Token {
	s.lexeme = ''
	for !s.done() {
		ch := s.next()
		pos := s.pos()
		ch_ascii := ch.ascii_str()

		// Single char tokens
		match ch {
			`\n` {
				s.col = 0
				s.line++
				return token.make(.nl, '\n', pos)
			}
			` `, `\t`, `\r` {
				return token.make(.whitespace, ch_ascii, pos)
			}
			`(` {
				return token.make(.lpar, ch_ascii, pos)
			}
			`)` {
				return token.make(.rpar, ch_ascii, pos)
			}
			`{` {
				return token.make(.lcbr, ch_ascii, pos)
			}
			`}` {
				return token.make(.rcbr, ch_ascii, pos)
			}
			`[` {
				return token.make(.lsbr, ch_ascii, pos)
			}
			`]` {
				return token.make(.rsbr, ch_ascii, pos)
			}
			`;` {
				return token.make(.semicolon, ch_ascii, pos)
			}
			`,` {
				return token.make(.comma, ch_ascii, pos)
			}
			`#` {
				return token.make(.hash, ch_ascii, pos)
			}
			else {}
		}

		// Two or more char tokens
		ch_peek_1 := s.peek(1)

		match ch {
			`+` {
				if s.match(ch_peek_1, `+`) {
					return token.make(.plus_plus, '++', pos)
				} else if s.match(ch_peek_1, `=`) {
					return token.make(.plus_assign, '+=', pos)
				}
				return token.make(.plus, ch_ascii, pos)
			}
			`-` {
				if s.match(ch_peek_1, `-`) {
					return token.make(.dash_dash, '--', pos)
				} else if s.match(ch_peek_1, `=`) {
					return token.make(.dash_assign, '-=', pos)
				}
				return token.make(.dash, ch_ascii, pos)
			}
			`*` {
				if s.match(ch_peek_1, `=`) {
					return token.make(.star_assign, '*=', pos)
				}
				return token.make(.star, ch_ascii, pos)
			}
			`.` {
				if s.match(ch_peek_1, `.`) {
					// if s.match(s.peek(1), `.`) {
					// 	return token.make(.ellipsis, '...', pos)
					// }
					return token.make(.dot_dot, '..', pos)
				}
				return token.make(.dot, ch_ascii, pos)
			}
			`=` {
				if s.match(ch_peek_1, `=`) {
					return token.make(.eq, '==', pos)
				}
				return token.make(.assign, ch_ascii, pos)
			}
			`!` {
				if s.match(ch_peek_1, `=`) {
					return token.make(.ne, '!=', pos)
				}
				return token.make(.not, ch_ascii, pos)
			}
			`:` {
				if s.match(ch_peek_1, `:`) {
					return token.make(.colon_colon, '::', pos)
				}
				if s.match(ch_peek_1, `=`) {
					return token.make(.decl_assign, ':=', pos)
				}
				return token.make(.colon, ch_ascii, pos)
			}
			`>` {
				if s.match(ch_peek_1, `>`) {
					if s.match(s.peek(1), `>`) {
						if s.match(s.peek(1), `=`) {
							return token.make(.unsigned_right_shift_assign, '>>>=', pos)
						}
						return token.make(.unsigned_right_shift, '>>>', pos)
					} else if s.match(s.peek(1), `=`) { // >>=
						return token.make(.right_shift_assign, '>>=', pos)
					}
					return token.make(.right_shift, '>>', pos)
				} else if s.match(ch_peek_1, `=`) {
					return token.make(.ge, '>=', pos)
				}
				return token.make(.gt, ch_ascii, pos)
			}
			`<` {
				if s.match(ch_peek_1, `<`) {
					if s.match(s.peek(1), `=`) {
						return token.make(.left_shift_assign, '<<=', pos)
					}
					return token.make(.left_shift, '<<', pos)
				} else if s.match(ch_peek_1, `=`) {
					return token.make(.le, '<=', pos)
				}
				return token.make(.lt, ch_ascii, pos)
			}
			`&` {
				if s.match(ch_peek_1, `&`) {
					if s.match(s.peek(1), `=`) { // &&=
						return token.make(.boolean_and_assign, '&&=', pos)
					}
					return token.make(.and, '&&', pos)
				} else if s.match(ch_peek_1, `=`) { // &=
					return token.make(.and_assign, '&=', pos)
				}
				return token.make(.amp, ch_ascii, pos)
			}
			`|` {
				if s.match(ch_peek_1, `|`) {
					if s.match(s.peek(1), `=`) { // ||=
						return token.make(.boolean_or_assign, '||=', pos)
					}
					return token.make(.or, '||', pos)
				} else if s.match(ch_peek_1, `=`) { // |=
					return token.make(.or_assign, '&=', pos)
				}
				return token.make(.pipe, ch_ascii, pos)
			}
			`/` {
				if ch_peek_1 == `/` {
					return s.scan_inline_comment()
				} else if ch_peek_1 == `*` {
					return s.scan_block_comment()
				} else if s.match(ch_peek_1, `=`) {
					return token.make(.slash_assign, '/=', pos)
				}
				return token.make(.slash, ch_ascii, pos)
			}
			else {}
		}

		if ch.is_digit() {
			return s.scan_number()
		} else if is_alpha(ch) {
			return s.scan_identifier()
		} else if is_quote(ch) {
			return s.scan_string()
		}

		if !s.done() {
			s.error('unexpected char "${ch_ascii}"', pos)
			// return token.make(.unknown, ch_ascii, s.pos())
		}
	}
	return token.make(.eof, '', s.pos())
}

pub fn (mut s Scanner) scan_string() token.Token {
	// s.lexeme = ''
	pos := s.pos()
	mut ch := s.cur()
	// mut ch_prev := ch
	is_rune := is_rune_quote(ch)
	mut ch_ascii := ch.ascii_str()
	if !is_quote(ch) {
		s.error('${@FILE_LINE} unexpected start of ${if is_rune { 'rune' } else { 'string' }} "${ch_ascii}"',
			pos)
	}
	s.lexeme += ch_ascii
	quote_start := ch
	for !s.done() {
		// ch_prev = ch
		ch = s.next()
		s.track_newline(ch)
		ch_ascii = ch.ascii_str()
		// TODO: add support for .string_interpolation token
		// See: https://github.com/munificent/craftinginterpreters/blob/master/note/answers/chapter16_scanning.md#1
		// (Mentions wren-lang)

		// handle "\'", '\"' and `\``...
		if ch == `\\` {
			ch_peek_1 := s.peek(1)
			if is_quote(ch_peek_1) {
				s.next()
				ch_ascii = '\\' + ch_ascii
			}
		}

		s.lexeme += ch_ascii
		if ch == quote_start {
			if is_rune_quote(ch) {
				return token.make(.rune, s.lexeme, pos)
			}
			return token.make(.string, s.lexeme, pos)
		}
	}
	s.error('${@FILE_LINE} unterminated ${if is_rune { 'rune' } else { 'string' }} "${s.lexeme}"',
		pos)
	return token.make(.error, '', s.pos())
}

pub fn (mut s Scanner) scan_number() token.Token {
	// s.lexeme = ''
	pos := s.pos()
	ch_cur := s.cur()
	mut ch_ascii := ch_cur.ascii_str()
	if !ch_cur.is_digit() {
		s.error('${@FILE_LINE} unexpected start of number "${ch_ascii}"', pos)
	}
	s.lexeme += ch_ascii
	mut ch_peek_1 := s.peek(1)
	if !is_number(ch_peek_1) {
		return token.make(.number, s.lexeme, pos)
	}
	for !s.done() {
		ch := s.next()
		ch_ascii = ch.ascii_str()
		ch_peek_1 = s.peek(1)
		s.lexeme += ch_ascii
		if !is_number(ch_peek_1) {
			return token.make(.number, s.lexeme, pos)
		}
	}
	s.error('${@FILE_LINE} unknown number "${s.lexeme}"', pos)
	return token.make(.error, '', s.pos())
}

pub fn (mut s Scanner) scan_identifier() token.Token {
	// s.lexeme = ''
	pos := s.pos()
	ch_cur := s.cur()
	mut ch_ascii := ch_cur.ascii_str()
	if !is_alpha(ch_cur) {
		s.error('${@FILE_LINE} unexpected start of identifier "${ch_ascii}"', pos)
	}
	s.lexeme += ch_ascii
	mut ch_peek_1 := s.peek(1)
	if !(is_alpha(ch_peek_1) || ch_peek_1.is_digit()) {
		// TODO: Optimize looking up keywords instead of using "from"...
		keyword_or_ident := token.Kind.from('key_' + s.lexeme) or { token.Kind.ident }
		return token.make(keyword_or_ident, s.lexeme, pos)
		// return token.make(token.Kind.from('key_' + s.lexeme) or { token.Kind.ident }, s.lexeme, pos)
	}
	for !s.done() {
		ch := s.next()
		ch_ascii = ch.ascii_str()
		s.lexeme += ch_ascii
		ch_peek_1 = s.peek(1)
		if is_alpha(ch_peek_1) || ch_peek_1.is_digit() {
			continue
		}
		// TODO: Optimize looking up keywords instead of using "from"...
		keyword_or_ident := token.Kind.from('key_' + s.lexeme) or { token.Kind.ident }
		return token.make(keyword_or_ident, s.lexeme, pos)
	}
	s.error('${@FILE_LINE} unknown identifier "${s.lexeme}"', pos)
	return token.make(.error, '', s.pos())
}

pub fn (mut s Scanner) scan_inline_comment() token.Token {
	// s.lexeme = ''
	pos := s.pos()
	ch_cur := s.cur()
	mut ch_ascii := ch_cur.ascii_str()
	if ch_cur != `/` {
		s.error('${@FILE_LINE} unexpected start of inline comment "${ch_ascii}"', pos)
	} else if s.peek(1) != `/` {
		s.error('${@FILE_LINE} unexpected 2nd start of inline comment "${s.peek(1).ascii_str()}"',
			pos)
	}
	s.lexeme += ch_ascii
	for !s.done() {
		ch := s.next()
		ch_ascii = ch.ascii_str()
		s.lexeme += ch_ascii
		if s.peek(1) != `\n` {
			continue
		}
		return token.make(.comment, s.lexeme, pos)
	}
	s.error('${@FILE_LINE} unknown inline comment "${s.lexeme}"', pos)
	return token.make(.error, '', s.pos())
}

pub fn (mut s Scanner) scan_block_comment() token.Token {
	// s.lexeme = ''
	pos := s.pos()
	mut balance := 0
	ch_cur := s.cur()
	mut ch_ascii := ch_cur.ascii_str()
	if ch_cur != `/` {
		s.error('${@FILE_LINE} unexpected 1st char of start block comment "${ch_ascii}"',
			pos)
	}
	s.lexeme += ch_ascii
	if !s.match(s.peek(1), `*`) {
		s.error('${@FILE_LINE} unexpected 2nd char of start block comment "${s.peek(1).ascii_str()}"',
			pos)
	}
	s.lexeme += '*'
	balance++
	for !s.done() {
		ch := s.next()
		s.track_newline(ch)
		ch_ascii = ch.ascii_str()
		s.lexeme += ch_ascii

		if ch == `/` && s.match(s.peek(1), `*`) {
			s.lexeme += s.cur().ascii_str()
			balance++
		}

		if ch == `*` && s.match(s.peek(1), `/`) {
			s.lexeme += s.cur().ascii_str()
			balance--
			if balance == 0 {
				return token.make(.comment, s.lexeme, pos)
			}
		}
	}
	s.error('${@FILE_LINE} unbalanced block comment "${s.lexeme}"', pos)
	return token.make(.error, '', s.pos())
}

pub fn (mut s Scanner) track_newline(ch u8) {
	if ch == `\n` {
		s.col = 0
		s.line++
	}
}

pub fn is_alpha(ch u8) bool {
	return ch.is_letter() || ch == `_`
}

pub fn is_end_of_name_sequence(ch u8) bool {
	return ch in [` `, `\n`, `\t`, `\r`, `(`]
}

pub fn is_number(ch u8) bool {
	return ch.is_digit() || ch in [`e`, `x`, `b`, `o`, `_`, `.`] // TODO: support `-`, `+` for scientific e notation later
}

pub fn is_quote(ch u8) bool {
	return ch in [`'`, `"`, `\``]
}

pub fn is_string_quote(ch u8) bool {
	return ch in [`'`, `"`]
}

pub fn is_rune_quote(ch u8) bool {
	return ch == `\``
}
