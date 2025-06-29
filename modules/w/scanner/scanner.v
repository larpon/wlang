module scanner

import w
import w.token

pub fn make(source string) Scanner {
	return Scanner{
		buffer: source.bytes()
	}
}

pub struct Scanner {
mut:
	index  int = -1
	col    int = -1
	line   int = 1
	lexeme string
	errors []w.Error
pub:
	buffer []u8
}

pub fn (s &Scanner) pos() w.Pos {
	return w.Pos{
		index: s.index
		col:   s.col
		line:  s.line
	}
}

pub fn (s &Scanner) done() bool {
	return s.index >= s.buffer.len
}

pub fn (mut s Scanner) scan_all() ![]token.Token {
	mut tokens := []token.Token{}
	for !s.done() {
		tokens << s.scan()!
	}
	return tokens
}

// next forwards the scanner by 1 character and returns current character.
pub fn (mut s Scanner) next() ?u8 {
	s.index++
	s.col++
	return s.cur()
	//  next_ch := s.cur()
	//  if next_ch != none {
	//    print('${next_ch.ascii_str()}')
	//  }
	// return next_ch
}

// match returns `true` if `ch_in` matches `ch_expect`, `false` otherwise.
// if `true` is returned the scanner also forwards to the next character.
pub fn (mut s Scanner) match(ch ?u8, ch_expect u8) bool {
	if is_char(ch, ch_expect) {
		s.next()
		return true
	}
	return false
}

// cur returns the character currently scanned.
pub fn (s &Scanner) cur() ?u8 {
	return s.buffer[s.index] or { none }
}

pub fn (mut s Scanner) peek(n u8) ?u8 {
	return s.buffer[s.index + n] or { none }
}

pub fn (mut s Scanner) scan() !token.Token {
	s.lexeme = ''
	for {
		if ch := s.next() {
			pos := s.pos()
			ch_ascii := ch.ascii_str()

			// Single char tokens
			match ch {
				`\n` {
					s.col = 0
					s.line++
					return token.make(.nl, '\n', token.empty, pos)
				}
				` `, `\t`, `\r` {
					return token.make(.whitespace, ch_ascii, token.empty, pos)
				}
				`(` {
					return token.make(.lpar, ch_ascii, token.empty, pos)
				}
				`)` {
					return token.make(.rpar, ch_ascii, token.empty, pos)
				}
				`{` {
					return token.make(.lcbr, ch_ascii, token.empty, pos)
				}
				`}` {
					return token.make(.rcbr, ch_ascii, token.empty, pos)
				}
				`]` {
					return token.make(.lsbr, ch_ascii, token.empty, pos)
				}
				`[` {
					return token.make(.rsbr, ch_ascii, token.empty, pos)
				}
				`;` {
					return token.make(.semi_colon, ch_ascii, token.empty, pos)
				}
				`,` {
					return token.make(.comma, ch_ascii, token.empty, pos)
				}
				else {}
			}

			// Two or more char tokens
			ch_peek_1 := s.peek(1)

			match ch {
				`+` {
					if s.match(ch_peek_1, `+`) {
						return token.make(.plus_plus, ch_ascii, token.empty, pos)
					} else if s.match(ch_peek_1, `=`) {
						return token.make(.plus_assign, ch_ascii, token.empty, pos)
					}
					return token.make(.plus, ch_ascii, token.empty, pos)
				}
				`-` {
					if s.match(ch_peek_1, `-`) {
						return token.make(.dash_dash, ch_ascii, token.empty, pos)
					} else if s.match(ch_peek_1, `=`) {
						return token.make(.dash_assign, ch_ascii, token.empty, pos)
					}
					return token.make(.dash, ch_ascii, token.empty, pos)
				}
				`*` {
					if s.match(ch_peek_1, `=`) {
						return token.make(.star_assign, ch_ascii, token.empty, pos)
					}
					return token.make(.star, ch_ascii, token.empty, pos)
				}
				`.` {
					if s.match(ch_peek_1, `.`) {
						if s.match(s.peek(1), `.`) {
							return token.make(.ellipsis, '...', token.empty, pos)
						}
						return token.make(.dot_dot, '..', token.empty, pos)
					}
					return token.make(.dot, ch_ascii, token.empty, pos)
				}
				`=` {
					if s.match(ch_peek_1, `=`) {
						return token.make(.eq, '==', token.empty, pos)
					}
					return token.make(.assign, ch_ascii, token.empty, pos)
				}
				`!` {
					if s.match(ch_peek_1, `=`) {
						return token.make(.ne, '!=', token.empty, pos)
					}
					return token.make(.not, ch_ascii, token.empty, pos)
				}
				`:` {
					if s.match(ch_peek_1, `=`) {
						return token.make(.decl_assign, ':=', token.empty, pos)
					}
					return token.make(.colon, ch_ascii, token.empty, pos)
				}
				`>` {
					if s.match(ch_peek_1, `>`) {
						if s.match(s.peek(1), `>`) {
							if s.match(s.peek(1), `=`) {
								return token.make(.unsigned_right_shift_assign, '>>>=',
									token.empty, pos)
							}
							return token.make(.unsigned_right_shift, '>>>', token.empty,
								pos)
						} else if s.match(s.peek(1), `=`) { // >>=
							return token.make(.right_shift_assign, '>>=', token.empty,
								pos)
						}
						return token.make(.right_shift, '>>', token.empty, pos)
					} else if s.match(ch_peek_1, `=`) {
						return token.make(.ge, '>=', token.empty, pos)
					}
					return token.make(.gt, ch_ascii, token.empty, pos)
				}
				`&` {
					if s.match(ch_peek_1, `&`) {
						if s.match(s.peek(1), `=`) { // &&=
							return token.make(.boolean_and_assign, '&&=', token.empty,
								pos)
						}
						return token.make(.and, '&&', token.empty, pos)
					} else if s.match(ch_peek_1, `=`) { // &=
						return token.make(.and_assign, '&=', token.empty, pos)
					}
					return token.make(.amp, ch_ascii, token.empty, pos)
				}
				`|` {
					if s.match(ch_peek_1, `|`) {
						if s.match(s.peek(1), `=`) { // ||=
							return token.make(.boolean_or_assign, '||=', token.empty,
								pos)
						}
						return token.make(.or, '||', token.empty, pos)
					} else if s.match(ch_peek_1, `=`) { // |=
						return token.make(.or_assign, '&=', token.empty, pos)
					}
					return token.make(.pipe, ch_ascii, token.empty, pos)
				}
				`/` {
					if is_char(ch_peek_1, `/`) {
						return s.scan_inline_comment()!
					} else if is_char(ch_peek_1, `*`) {
						return s.scan_block_comment()!
					}
					return token.make(.slash, ch_ascii, token.empty, pos)
				}
				else {}
			}

			if ch.is_digit() {
				return s.scan_number()!
			} else if is_alpha(ch) {
				return s.scan_identifier()!
			} else if is_quote(ch) {
				return s.scan_string()!
			}
			return s.error('unexpected char "${ch_ascii}"', pos.index - 1)
			// return token.make(.unknown, ch_ascii, token.empty, s.pos())
		} else {
			break
		}
	}
	return token.make(.eof, '', token.empty, s.pos())
}

pub fn (mut s Scanner) scan_string() !token.Token {
	pos := s.pos()
	if ch_cur := s.cur() {
		mut ch_ascii := ch_cur.ascii_str()
		if !is_quote(ch_cur) {
			return error('${@FILE_LINE} unexpected start of string "${ch_ascii}"')
		}
		s.lexeme += ch_ascii
		quote_start := ch_cur
		for !s.done() {
			if ch := s.next() {
				s.track_newline(ch)
				ch_ascii = ch.ascii_str()
				s.lexeme += ch_ascii
				if ch == quote_start {
					if ch == `\`` {
						return token.make(.rune, s.lexeme, token.empty, pos)
					}
					return token.make(.string, s.lexeme, token.empty, pos)
				}
			}
		}
		return error('${@FILE_LINE} unterminated string "${s.lexeme}"')
	}
	return error('error parsing string token (no char)')
}

pub fn (mut s Scanner) scan_number() !token.Token {
	pos := s.pos()
	if ch_cur := s.cur() {
		mut ch_ascii := ch_cur.ascii_str()
		if !ch_cur.is_digit() {
			return error('${@FILE_LINE} unexpected start of number "${ch_ascii}"')
		}
		s.lexeme += ch_ascii
		mut ch_peek_1 := s.peek(1)
		if !is_number(ch_peek_1) {
			return token.make(.number, s.lexeme, token.empty, pos)
		}
		for !s.done() {
			if ch := s.next() {
				ch_ascii = ch.ascii_str()
				ch_peek_1 = s.peek(1)
				s.lexeme += ch_ascii
				if !is_number(ch_peek_1) {
					return token.make(.number, s.lexeme, token.empty, pos)
				}
			}
		}
		return error('${@FILE_LINE} unknown number "${s.lexeme}"')
	}
	return error('error parsing number token (no char)')
}

pub fn (mut s Scanner) scan_identifier() !token.Token {
	pos := s.pos()
	if ch_cur := s.cur() {
		mut ch_ascii := ch_cur.ascii_str()
		if !is_alpha(ch_cur) {
			return error('${@FILE_LINE} unexpected start of identifier "${ch_ascii}"')
		}
		s.lexeme += ch_ascii
		for !s.done() {
			if ch := s.next() {
				ch_ascii = ch.ascii_str()
				s.lexeme += ch_ascii
				if ch_peek_1 := s.peek(1) {
					if is_alpha(ch_peek_1) || ch_peek_1.is_digit() {
						continue
					}
				}
				return token.make(token.Kind.to_keyword(s.lexeme) or { token.Kind.ident },
					s.lexeme, token.empty, pos)
			}
		}
		return error('${@FILE_LINE} unknown identifier "${s.lexeme}"')
	}
	return error('error parsing identifier token (no char)')
}

pub fn (mut s Scanner) scan_inline_comment() !token.Token {
	pos := s.pos()
	if ch_cur := s.cur() {
		mut ch_ascii := ch_cur.ascii_str()
		if !is_char(ch_cur, `/`) {
			return error('${@FILE_LINE} unexpected start of inline comment "${ch_ascii}"')
		} else if ch_next := s.peek(1) {
			if !is_char(ch_next, `/`) {
				return error('${@FILE_LINE} unexpected 2nd start of inline comment "${ch_next.ascii_str()}"')
			}
		}
		s.lexeme += ch_ascii
		for !s.done() {
			if ch := s.next() {
				ch_ascii = ch.ascii_str()
				s.lexeme += ch_ascii
				if ch_peek_1 := s.peek(1) {
					if !is_char(ch_peek_1, `\n`) {
						continue
					}
				}
				return token.make(.comment, s.lexeme, token.empty, pos)
			}
		}
		return error('${@FILE_LINE} unknown inline comment "${s.lexeme}"')
	}
	return error('error parsing inline comment token (no char)')
}

pub fn (mut s Scanner) scan_block_comment() !token.Token {
	pos := s.pos()
	mut balance := 0
	if ch_cur := s.cur() {
		mut ch_ascii := ch_cur.ascii_str()
		if !is_char(ch_cur, `/`) {
			return error('${@FILE_LINE} unexpected 1st char of start block comment "${ch_ascii}"')
		}
		s.lexeme += ch_ascii
		if !s.match(s.peek(1), `*`) {
			if ch_next := s.peek(1) {
				return error('${@FILE_LINE} unexpected 2nd char of start block comment "${ch_next.ascii_str()}"')
			} else {
				return error('${@FILE_LINE} missing 2nd char of start block comment')
			}
		}
		s.lexeme += '*'
		balance++
		for !s.done() {
			if ch := s.next() {
				s.track_newline(ch)
				ch_ascii = ch.ascii_str()
				s.lexeme += ch_ascii

				if ch == `/` && s.match(s.peek(1), `*`) {
					if ch_ := s.cur() {
						s.lexeme += ch_.ascii_str()
					}
					balance++
				}

				if ch == `*` && s.match(s.peek(1), `/`) {
					if ch_ := s.cur() {
						s.lexeme += ch_.ascii_str()
					}
					balance--
					if balance == 0 {
						return token.make(.comment, s.lexeme, token.empty, pos)
					}
				}
			}
		}
		return error('${@FILE_LINE} unbalanced block comment "${s.lexeme}"')
	}
	return error('error parsing block comment token (no char)')
}

pub fn (mut s Scanner) track_newline(ch ?u8) {
	if ch_unwrap := ch {
		if ch_unwrap == `\n` {
			s.col = 0
			s.line++
		}
	}
}

pub fn (mut s Scanner) error(msg string, start_index int) !token.Token {
	cur_pos := s.pos()
	// excerpt := s.buffer[start_index..cur_pos.index].clone().bytestr()
	surround := s.buffer#[start_index - 10..cur_pos.index + 10].clone().bytestr()
	return error(msg + ' "${surround}"')
}

pub fn is_alpha(ch_opt ?u8) bool {
	if ch_opt != none {
		return ch_opt.is_letter() || ch_opt == `_`
	}
	return false
}

pub fn is_char(ch_opt ?u8, ch u8) bool {
	if ch_opt != none {
		return ch_opt == ch
	}
	return false
}

pub fn is_end_of_name_sequence(ch ?u8) bool {
	if ch != none {
		return ch in [` `, `\n`, `\t`, `\r`, `(`]
	}
	return true
}

pub fn is_number(ch ?u8) bool {
	if ch != none {
		return ch.is_digit() || ch in [`-`, `+`, `e`, `x`, `b`, `o`, `_`, `.`]
	}
	return false
}

pub fn is_quote(ch u8) bool {
	return ch in [`'`, `"`, `\``]
}
