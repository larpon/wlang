// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module lexer

import strings
import w
// import w.facts as _ { Facts }
// import w.util
import w.token

$if time_lexer ? || time_all ? {
	import time
}

const c_number_extra_chars = [`x`, `X`, `o`, `O`, `_`, `.`]
const c_number_base_chars = [`b`, `B`, `x`, `X`, `o`, `O`]
const c_number_exponent_chars = [`e`, `E`]
const c_number_sign_chars = [`+`, `-`]

const c_ascii_strs = build_ascii_strs()

fn build_ascii_strs() []string {
	mut a := []string{len: 256}
	for i in 0 .. 256 {
		a[i] = u8(i).ascii_str()
	}
	return a
}

pub fn make(config Config) Lexer {
	return Lexer{
		config: config
		buffer: config.buffer // source.bytes()
		lexeme: strings.new_builder(128)
	}
}

@[params]
pub struct Config {
pub:
	wtrace   w.Trace
	input_id w.InputId
	// debug    string
	buffer []u8
}

pub struct Stats {
pub mut:
	comptime_load_count   u16
	comptime_code_count   u16
	comptime_import_count u16
}

pub struct Lexer {
mut:
	index  int = -1
	col    int
	line   int = 1
	lexeme strings.Builder
	prev   token.Token
	stats  Stats
	// `$c <lib> { ... }` block // TODO: this is a bit *meh*. Should probably be real language syntax...
	in_c_directive  bool
	pending_c_block bool
pub:
	config Config
	buffer []u8
pub mut:
	errors []w.WError
}

pub fn (l &Lexer) stats() Stats {
	return l.stats
}

pub fn (mut l Lexer) error(msg string, pos w.Pos) {
	l.errors << l.make_w_error(msg, pos: pos)
	// TODO: make logic for syncronization of lexer state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
}

pub fn (l &Lexer) make_w_error(msg string, error_config w.WErrorConfig) w.WError {
	return w.make_error(.lexer, msg, error_config)
}

pub fn (l &Lexer) pos() w.Pos {
	return w.Pos{
		input_id: l.config.input_id
		index:    l.index
		line:     l.line
		len:      1
		col:      l.col
	}
}

pub fn (l &Lexer) done() bool {
	return l.index >= l.buffer.len
}

pub fn (mut l Lexer) lex_all() []token.Token {
	$if time_lexer ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			// mut snippet := if l.config.debug != '' { '${l.config.debug}":"' } else { '' }
			snippet := l.buffer#[..50].bytestr().replace_each(['\n', ' ', '\r', '', '\t', ' '])
			eprintln('${l.config.wtrace.indent('*')} lexer ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${l.config.input_id}: "${snippet}")')
		}
	}
	mut tokens := []token.Token{cap: l.buffer.len / 2 + 16} // estimate / preallocate token amount to minimize grow allocations
	for !l.done() {
		tokens << l.lex()
	}
	unsafe { l.lexeme.free() }
	return tokens
}

// next forwards the lexer by 1 character and returns current character.
pub fn (mut l Lexer) next() u8 {
	l.index++
	l.col++
	return l.cur()
}

// match returns `true` if `ch_in` matches `ch_expect`, `false` otherwise.
// if `true` is returned the lexer also forwards to the next character.
pub fn (mut l Lexer) match(ch u8, ch_expect u8) bool {
	if ch == ch_expect {
		l.next()
		return true
	}
	return false
}

// cur returns the character currently lexed.
pub fn (l &Lexer) cur() u8 {
	return l.buffer[l.index] or { `\0` }
}

pub fn (l &Lexer) peek(n i8) u8 {
	return l.buffer[l.index + n] or { `\0` }
}

pub fn (mut l Lexer) lex() token.Token {
	defer {
		l.prev = $res()
	}
	l.lexeme.clear()
	if l.pending_c_block {
		l.pending_c_block = false
		return l.c_block()
	}
	for !l.done() {
		ch := l.next()
		pos := l.pos()
		ch_ascii := c_ascii_strs[ch]

		// Single char tokens
		match ch {
			`\n` {
				l.col = 0
				l.line++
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
				if l.in_c_directive {
					l.in_c_directive = false
					l.pending_c_block = true
				}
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
			`$` {
				return token.make(.dollar, ch_ascii, pos)
			}
			`@` {
				return token.make(.at, ch_ascii, pos)
			}
			else {}
		}

		// Two or more char tokens
		ch_peek_1 := l.peek(1)

		match ch {
			`+` {
				if l.match(ch_peek_1, `+`) {
					return token.make(.plus_plus, '++', pos)
				} else if l.match(ch_peek_1, `=`) {
					return token.make(.plus_assign, '+=', pos)
				}
				return token.make(.plus, ch_ascii, pos)
			}
			`-` {
				if l.match(ch_peek_1, `-`) {
					return token.make(.dash_dash, '--', pos)
				} else if l.match(ch_peek_1, `=`) {
					return token.make(.dash_assign, '-=', pos)
				}
				return token.make(.dash, ch_ascii, pos)
			}
			`*` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.star_assign, '*=', pos)
				}
				// reject `**` and `* *`
				mut n := i8(1)
				for l.peek(n) in [` `, `\t`]! {
					n++
				}
				if l.peek(n) == `*` {
					l.errors << l.make_w_error('`**` is not a "power of" operator in W',
						pos:     pos.with_len(int(n) + 1)
						details: w.Details{
							text: 'For "power of" use `math.pow(base, exponent)` from the `math` module.\nTo dereference a pointer next to a multiplication, use parentheses: `a * (*p)`'
						}
					)
				}
				return token.make(.star, ch_ascii, pos)
			}
			`.` {
				if l.match(ch_peek_1, `.`) {
					if l.match(l.peek(1), `.`) {
						return token.make(.ellipsis, '...', pos)
					}
					return token.make(.dot_dot, '..', pos)
				}
				return token.make(.dot, ch_ascii, pos)
			}
			`=` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.eq, '==', pos)
				}
				return token.make(.assign, ch_ascii, pos)
			}
			`!` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.ne, '!=', pos)
				}
				// `!in` (negated membership) - `!` immediately followed by the `in` keyword.
				if ch_peek_1 == `i` && l.peek(2) == `n` && !is_alpha(l.peek(3))
					&& !l.peek(3).is_digit() {
					l.next() // consume `i`
					l.next() // consume `n`
					return token.make(.not_in, '!in', pos)
				}
				return token.make(.not, ch_ascii, pos)
			}
			`:` {
				if l.match(ch_peek_1, `:`) {
					return token.make(.colon_colon, '::', pos)
				}
				if l.match(ch_peek_1, `=`) {
					return token.make(.decl_assign, ':=', pos)
				}
				return token.make(.colon, ch_ascii, pos)
			}
			`>` {
				if l.match(ch_peek_1, `>`) {
					if l.match(l.peek(1), `>`) {
						if l.match(l.peek(1), `=`) {
							return token.make(.unsigned_right_shift_assign, '>>>=', pos)
						}
						return token.make(.unsigned_right_shift, '>>>', pos)
					} else if l.match(l.peek(1), `=`) { // >>=
						return token.make(.right_shift_assign, '>>=', pos)
					}
					return token.make(.right_shift, '>>', pos)
				} else if l.match(ch_peek_1, `=`) {
					return token.make(.ge, '>=', pos)
				}
				return token.make(.gt, ch_ascii, pos)
			}
			`<` {
				if l.match(ch_peek_1, `<`) {
					if l.match(l.peek(1), `=`) {
						return token.make(.left_shift_assign, '<<=', pos)
					}
					return token.make(.left_shift, '<<', pos)
				} else if l.match(ch_peek_1, `=`) {
					return token.make(.le, '<=', pos)
				} else if l.match(ch_peek_1, `-`) {
					return token.make(.arrow, '<-', pos)
				}
				return token.make(.lt, ch_ascii, pos)
			}
			`&` {
				if ch_peek_1 == `&` {
					peek_2 := l.peek(2)
					if peek_2 == `=` { // &&=
						l.next() // consume second &
						l.next() // consume =
						return token.make(.boolean_and_assign, '&&=', pos)
					}
					if peek_2 in [` `, `\n`, `\t`, `\r`, `\0`]! {
						// `&& ` - logical AND (whitespace or EOF after second &)
						l.next() // consume second &
						return token.make(.and, '&&', pos)
					}
					// `&&<non-whitespace>` - pointer deref, emit single &
					return token.make(.amp, ch_ascii, pos)
				}
				if l.match(ch_peek_1, `=`) { // &=
					return token.make(.and_assign, '&=', pos)
				}
				return token.make(.amp, ch_ascii, pos)
			}
			`|` {
				if l.match(ch_peek_1, `|`) {
					if l.match(l.peek(1), `=`) { // ||=
						return token.make(.boolean_or_assign, '||=', pos)
					}
					return token.make(.or, '||', pos)
				} else if l.match(ch_peek_1, `=`) { // |=
					return token.make(.or_assign, '|=', pos)
				}
				return token.make(.pipe, ch_ascii, pos)
			}
			`/` {
				if ch_peek_1 == `/` {
					return l.inline_comment()
				} else if ch_peek_1 == `*` {
					return l.block_comment()
				} else if l.match(ch_peek_1, `=`) {
					return token.make(.slash_assign, '/=', pos)
				}
				return token.make(.slash, ch_ascii, pos)
			}
			`^` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.xor_assign, '^=', pos)
				}
				return token.make(.xor, ch_ascii, pos)
			}
			`~` {
				return token.make(.bit_not, ch_ascii, pos)
			}
			`%` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.mod_assign, '%=', pos)
				}
				return token.make(.mod, ch_ascii, pos)
			}
			`?` {
				return token.make(.question, ch_ascii, pos)
			}
			else {}
		}

		if ch.is_digit() {
			tok := l.number()
			if tok.kind == .number && !l.validate_number(tok.lexeme, tok.pos()) {
				return token.make(.error, '', tok.pos())
			}
			return tok
		} else if ch == `r` && is_string_quote(ch_peek_1) {
			return l.raw_string()
		} else if is_alpha(ch) {
			return l.identifier()
		} else if is_quote(ch) {
			return l.strings()
		}

		if !l.done() {
			l.error('unexpected char "${ch_ascii}"', pos)
			// return token.make(.unknown, ch_ascii, l.pos())
		}
	}
	return token.make(.eof, '', l.pos())
}

pub fn (mut l Lexer) strings() token.Token {
	// l.lexeme = ''
	pos := l.pos()
	mut ch := l.cur()
	// mut ch_prev := ch
	is_rune := is_rune_quote(ch)
	if !is_quote(ch) {
		l.error('(${@FILE_LINE}) unexpected start of ${if is_rune { 'rune' } else { 'string' }} "${ch.ascii_str()}"',
			pos)
	}
	l.lexeme.write_u8(ch)
	quote_start := ch
	for !l.done() {
		// ch_prev = ch
		ch = l.next()
		l.track_newline(ch)

		// `${ ... }` string interpolation is captured "raw". Later the parser will parse it properly
		if !is_rune && ch == `$` && l.peek(1) == `{` {
			l.lexeme.write_u8(ch) // `$`
			l.lexeme.write_u8(l.next()) // `{`
			mut depth := 1
			for depth > 0 && !l.done() {
				c2 := l.next()
				l.track_newline(c2)
				if is_string_quote(c2) {
					l.lexeme.write_u8(c2)
					for !l.done() {
						c3 := l.next()
						l.track_newline(c3)
						if c3 == `\\` && (is_quote(l.peek(1)) || l.peek(1) == `\\`) {
							l.lexeme.write_u8(`\\`)
							l.lexeme.write_u8(l.next())
							continue
						}
						l.lexeme.write_u8(c3)
						if c3 == c2 {
							break
						}
					}
					continue
				}
				if c2 == `{` {
					depth++
				} else if c2 == `}` {
					depth--
				}
				l.lexeme.write_u8(c2)
			}
			continue
		}

		// handle "\'", '\"', `\``, a trailing escaped backslash like '\\' and `\$`
		if ch == `\\` {
			ch_peek_1 := l.peek(1)
			if is_quote(ch_peek_1) || ch_peek_1 == `\\` || ch_peek_1 == `$` {
				l.next()
				l.lexeme.write_u8(`\\`)
				l.lexeme.write_u8(ch_peek_1)
				continue
			}
		}

		l.lexeme.write_u8(ch)
		if ch == quote_start {
			if is_rune_quote(ch) {
				return token.make(.rune, l.lexeme.str(), pos)
			}
			return token.make(.string, l.lexeme.str(), pos)
		}
	}
	l.error('(${@FILE_LINE}) unterminated ${if is_rune { 'rune' } else { 'string' }} "${l.lexeme.str()}"',
		pos)
	return token.make(.error, '', l.pos())
}

// raw_string lexes a raw string literal `r'...'`
pub fn (mut l Lexer) raw_string() token.Token {
	pos := l.pos()
	l.lexeme.write_u8(l.cur()) // `r`
	quote := l.next()
	l.lexeme.write_u8(quote)
	for !l.done() {
		ch := l.next()
		l.track_newline(ch)
		l.lexeme.write_u8(ch)
		if ch == quote {
			return token.make(.string, l.lexeme.str(), pos)
		}
	}
	l.error('(${@FILE_LINE}) unterminated raw string "${l.lexeme.str()}"', pos)
	return token.make(.error, '', l.pos())
}

pub fn (mut l Lexer) number() token.Token {
	// l.lexeme = ''
	pos := l.pos()
	ch_cur := l.cur()
	if !ch_cur.is_digit() {
		l.error('(${@FILE_LINE}) unexpected start of number "${ch_cur.ascii_str()}"',
			pos)
	}
	l.lexeme.write_u8(ch_cur)
	mut ch_peek_1 := l.peek(1)
	if !is_number(ch_peek_1) || (ch_peek_1 == `.` && l.peek(2) == `.`) {
		return token.make(.number, l.lexeme.str(), pos)
	}
	for !l.done() {
		ch := l.next()
		ch_peek_1 = l.peek(1)
		l.lexeme.write_u8(ch)
		// `e+` or `e-`
		if ch in c_number_exponent_chars && ch_peek_1 in c_number_sign_chars {
			l.lexeme.write_u8(l.next())
			ch_peek_1 = l.peek(1)
		}
		if !is_number(ch_peek_1) || (ch_peek_1 == `.` && l.peek(2) == `.`) {
			return token.make(.number, l.lexeme.str(), pos)
		}
	}
	l.error('(${@FILE_LINE}) unknown number "${l.lexeme.str()}"', pos)
	return token.make(.error, '', l.pos())
}

pub fn (mut l Lexer) identifier() token.Token {
	// l.lexeme = ''
	pos := l.pos()
	ch_cur := l.cur()
	if !is_alpha(ch_cur) {
		l.error('(${@FILE_LINE}) unexpected start of identifier "${ch_cur.ascii_str()}"',
			pos)
	}
	l.lexeme.write_u8(ch_cur)
	mut ch_peek_1 := l.peek(1)
	// TODO: de-dup these nearly identical code sections.
	if !(is_alpha(ch_peek_1) || ch_peek_1.is_digit()) {
		lexeme := l.lexeme.str()
		// TODO: Optimize looking up keywords instead of using "from"...
		keyword_or_ident := if l.prev.kind in [.dollar, .at]! {
			// compile time is always `$<ident>`, even keywords
			match lexeme {
				'load' { l.stats.comptime_load_count++ }
				'code' { l.stats.comptime_code_count++ }
				'import' { l.stats.comptime_import_count++ }
				'c', 'test' { l.in_c_directive = l.prev.kind == .dollar }
				else {}
			}
			token.Kind.ident
		} else {
			token.keyword_kind(lexeme) or { token.Kind.ident }
		}
		return token.make(keyword_or_ident, lexeme, pos)
		// return token.make(token.keyword_kind(lexeme) or { token.Kind.ident }, lexeme, pos)
	}
	for !l.done() {
		ch := l.next()
		l.lexeme.write_u8(ch)
		ch_peek_1 = l.peek(1)
		if is_alpha(ch_peek_1) || ch_peek_1.is_digit() {
			continue
		}
		lexeme := l.lexeme.str()
		// TODO: Optimize looking up keywords instead of using "from"...
		keyword_or_ident := if l.prev.kind in [.dollar, .at]! {
			// compile time is always `$<ident>`, even keywords
			match lexeme {
				'load' { l.stats.comptime_load_count++ }
				'code' { l.stats.comptime_code_count++ }
				'import' { l.stats.comptime_import_count++ }
				'c', 'test' { l.in_c_directive = l.prev.kind == .dollar }
				else {}
			}
			token.Kind.ident
		} else {
			token.keyword_kind(lexeme) or { token.Kind.ident }
		}
		return token.make(keyword_or_ident, lexeme, pos)
	}
	l.error('(${@FILE_LINE}) unknown identifier "${l.lexeme.str()}"', pos)
	return token.make(.error, '', l.pos())
}

// c_block "parse" the body of a `$c <lib> { ... }` block including the closing `}`.
// TODO: this is a bit *meh* - but aids C gen development, it could/should probably be real language syntax...
pub fn (mut l Lexer) c_block() token.Token {
	pos := l.pos()
	mut lines := []string{}
	mut s := ''
	for !l.done() {
		ch := l.next()
		if ch == `\n` {
			l.col = 0
			l.line++
			trimmed := s.trim_space()
			if trimmed == '}' {
				return token.make(.string, lines.join('\n'), pos)
			}
			if trimmed != '' {
				lines << trimmed
			}
			s = ''
			continue
		}
		s += ch.ascii_str()
	}

	return token.make(.string, lines.join('\n'), pos)
}

pub fn (mut l Lexer) inline_comment() token.Token {
	// l.lexeme = ''
	pos := l.pos()
	ch_cur := l.cur()
	if ch_cur != `/` {
		l.error('(${@FILE_LINE}) unexpected start of inline comment "${ch_cur.ascii_str()}"',
			pos)
	} else if l.peek(1) != `/` {
		l.error('(${@FILE_LINE}) unexpected 2nd start of inline comment "${l.peek(1).ascii_str()}"',
			pos)
	}
	l.lexeme.write_u8(ch_cur)
	for !l.done() {
		ch := l.next()
		l.lexeme.write_u8(ch)
		// terminate before the next newline, or at end of input (which may be a comment)
		if l.peek(1) == `\n` || l.index + 1 >= l.buffer.len {
			return token.make(.comment, l.lexeme.str(), pos)
		}
	}
	l.error('(${@FILE_LINE}) unknown inline comment "${l.lexeme.str()}"', pos)
	return token.make(.error, '', l.pos())
}

pub fn (mut l Lexer) block_comment() token.Token {
	// l.lexeme = ''
	pos := l.pos()
	mut balance := 0
	ch_cur := l.cur()
	if ch_cur != `/` {
		l.error('(${@FILE_LINE}) unexpected 1st char of start block comment "${ch_cur.ascii_str()}"',
			pos)
	}
	l.lexeme.write_u8(ch_cur)
	if !l.match(l.peek(1), `*`) {
		l.error('(${@FILE_LINE}) unexpected 2nd char of start block comment "${l.peek(1).ascii_str()}"',
			pos)
	}
	l.lexeme.write_u8(`*`)
	balance++
	for !l.done() {
		ch := l.next()
		l.track_newline(ch)
		l.lexeme.write_u8(ch)

		if ch == `/` && l.match(l.peek(1), `*`) {
			l.lexeme.write_u8(l.cur())
			balance++
		}

		if ch == `*` && l.match(l.peek(1), `/`) {
			l.lexeme.write_u8(l.cur())
			balance--
			if balance == 0 {
				return token.make(.comment, l.lexeme.str(), pos)
			}
		}
	}
	l.error('(${@FILE_LINE}) unbalanced block comment "${l.lexeme.str()}"', pos)
	return token.make(.error, '', l.pos())
}

pub fn (mut l Lexer) track_newline(ch u8) {
	if ch == `\n` {
		l.col = 0
		l.line++
	}
}

pub fn is_alpha(ch u8) bool {
	return ch.is_letter() || ch == `_`
}

pub fn is_end_of_name_sequence(ch u8) bool {
	return ch in [` `, `\n`, `\t`, `\r`, `(`]!
}

pub fn is_number(ch u8) bool {
	return ch.is_hex_digit() || ch in c_number_extra_chars
}

fn (mut l Lexer) validate_number(lexeme string, pos w.Pos) bool {
	if lexeme.ends_with('_') {
		l.error('number literal cannot end with "_": "${lexeme}"', pos)
		return false
	}
	is_hex := lexeme.len > 2 && lexeme[0] == `0` && lexeme[1] in [`x`, `X`]!
	for i, ch in lexeme {
		if ch == `_` && i > 0 && !(is_hex && i > 2) {
			prev := lexeme[i - 1]
			if prev in c_number_base_chars || prev in c_number_exponent_chars
				|| prev in c_number_sign_chars {
				l.error('"_" cannot follow "${prev.ascii_str()}" in number literal: "${lexeme}"',
					pos)
				return false
			}
		}
	}
	// For hex literals (0x/0X), underscores must separate groups with an even number of hex digits
	if lexeme.len > 2 && lexeme[0] == `0` && lexeme[1] in [`x`, `X`]! {
		hex_part := lexeme[2..]
		if hex_part.contains('_') {
			for seg in hex_part.split('_') {
				if seg.len % 2 != 0 {
					l.error('hex literal groups separated by "_" must have an even number of digits: "${lexeme}"',
						pos)
					return false
				}
			}
		}
	}
	return true
}

pub fn is_quote(ch u8) bool {
	return ch in [`'`, `"`, `\``]!
}

pub fn is_string_quote(ch u8) bool {
	return ch in [`'`, `"`]!
}

pub fn is_rune_quote(ch u8) bool {
	return ch == `\``
}
