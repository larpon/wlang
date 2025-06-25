module scanner

import w.token
import v.util as vutil

pub struct Scanner {
mut:
	index  int = -1
	col    int = -1
	line   int = 1
	lexeme string
	tokens []token.Token
pub:
	buffer []u8
}

pub fn make(source string) Scanner {
	return Scanner{
		buffer: source.bytes()
	}
}

pub fn (s &Scanner) pos() token.Pos {
	return token.Pos{
		index: s.index
		col:   s.col
		line:  s.line
	}
}

pub fn (s &Scanner) done() bool {
	return s.index >= s.buffer.len
}

pub fn (mut s Scanner) scan() ![]token.Token {
	for !s.done() {
		s.tokens << s.next_token()!
	}
	return s.tokens
}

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

pub fn (mut s Scanner) cur() ?u8 {
	return s.buffer[s.index] or { none }
}

pub fn (mut s Scanner) peek(n u8) ?u8 {
	return s.buffer[s.index + n] or { none }
}

pub fn (mut s Scanner) next_token() !token.Token {
	s.lexeme = ''
	for {
		if ch := s.next() {
			ch_ascii := ch.ascii_str()
			is_name_char := vutil.is_name_char(ch)
			ch_peek_1 := s.peek(1)
			ch_peek_2 := s.peek(2)

			if is_name_char && !vutil.is_name_char(ch_peek_1 or { 0 }) {
				t := token.make(.name, s.lexeme + ch_ascii, token.empty, s.pos())
				s.lexeme = ''
				return t
			}

			match ch {
				`\n` {
					t := token.make(.nl, '\n', token.empty, s.pos())
					s.col = 0
					s.line++
					return t
				}
				` `, `\t`, `\r` {
					return token.make(.whitespace, ch_ascii, token.empty, s.pos())
				}
				`(` {
					return token.make(.lpar, ch_ascii, token.empty, s.pos())
				}
				`)` {
					return token.make(.rpar, ch_ascii, token.empty, s.pos())
				}
				`{` {
					return token.make(.lcbr, ch_ascii, token.empty, s.pos())
				}
				`}` {
					return token.make(.rcbr, ch_ascii, token.empty, s.pos())
				}
				`]` {
					return token.make(.lsbr, ch_ascii, token.empty, s.pos())
				}
				`[` {
					return token.make(.rsbr, ch_ascii, token.empty, s.pos())
				}
				`;` {
					return token.make(.semicolon, ch_ascii, token.empty, s.pos())
				}
				`-` {
					return token.make(.minus, ch_ascii, token.empty, s.pos())
				}
				`+` {
					return token.make(.plus, ch_ascii, token.empty, s.pos())
				}
				`,` {
					return token.make(.comma, ch_ascii, token.empty, s.pos())
				}
				`.` {
					if is_char(ch_peek_1, `.`) && is_char(ch_peek_2, `.`) {
						s.next()
						s.next()
						return token.make(.ellipsis, '...', token.empty, s.pos())
					} else if is_char(ch_peek_1, `.`) {
						s.next()
						return token.make(.dotdot, '..', token.empty, s.pos())
					}
					return token.make(.dot, ch_ascii, token.empty, s.pos())
				}
				`:` {
					if is_char(ch_peek_1, `=`) {
						s.next()
						return token.make(.decl_assign, ':=', token.empty, s.pos())
					}
					return token.make(.colon, ch_ascii, token.empty, s.pos())
				}
				else {}
			}
			if ch.is_digit() {
				return s.parse_number_token()!
			} else if is_name_char {
				s.lexeme += ch.ascii_str()
				continue
			} else if is_quote(ch) {
				return s.parse_string_token()!
			} else {
				return error('unsupported char "${ch_ascii}"')
				// return token.make(.unknown, ch_ascii, token.empty, s.pos())
			}
		} else {
			break
		}
	}
	return token.make(.eof, '', token.empty, s.pos())
}

pub fn (mut s Scanner) parse_string_token() !token.Token {
	if ch_cur := s.cur() {
		mut ch_ascii := ch_cur.ascii_str()
		if !is_quote(ch_cur) {
			return error('${@FILE_LINE} unexpected start of string "${ch_ascii}"')
		}
		s.lexeme += ch_ascii
		quote_start := ch_cur
		pos := s.pos()
		for !s.done() {
			if ch := s.next() {
				ch_ascii = ch.ascii_str()
				s.lexeme += ch_ascii
				if ch == quote_start {
					return token.make(.str, s.lexeme, token.empty, pos)
				}
			}
		}
		return error('${@FILE_LINE} unterminated string "${s.lexeme}"')
	}
	return error('error parsing string token (no char)')
}

pub fn (mut s Scanner) parse_number_token() !token.Token {
	if ch_cur := s.cur() {
		mut ch_ascii := ch_cur.ascii_str()
		if !ch_cur.is_digit() {
			return error('${@FILE_LINE} unexpected start of number "${ch_ascii}"')
		}
		s.lexeme += ch_ascii
		pos := s.pos()
		for !s.done() {
			if ch := s.next() {
				ch_ascii = ch.ascii_str()
				ch_peek_1 := s.peek(1)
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
