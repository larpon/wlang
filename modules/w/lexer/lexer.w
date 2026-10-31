// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import w
$import w.token

$if @d.time_lexer || @d.time_all {
	$import time
}

c_number_extra_chars :[6]u8: [`x`, `X`, `o`, `O`, `_`, `.`]
c_number_base_chars :[6]u8: [`b`, `B`, `x`, `X`, `o`, `O`]
c_number_exponent_chars :[2]u8: [`e`, `E`]
c_number_sign_chars :[2]u8: [`+`, `-`]

pub fn make(config Config) Lexer {
	return Lexer{
		config: config
		buffer: config.buffer // source.bytes()
		lexeme: strings.new_builder(0, config.allocator) // NOTE: currently only `$c` blocks build a lexeme...
		errors: []w.WError{@allocator: config.allocator}
	}
}

@[params]
pub struct Config {
	wtrace       w.Trace
	input_id     w.InputId
	// debug    string
	buffer       []u8
	allocator    mem.Allocator
	keep_ignored bool
}

pub struct Stats {
	comptime_load_count   u16
	comptime_code_count   u16
	comptime_import_count u16
}

pub struct Lexer {
	index           int = -1
	col             int
	line            int = 1
	lexeme          strings.Builder
	prev_kind       token.Kind // kind of previous lexed token
	stats           Stats
	// `$c <lib> { ... }` block // TODO: this is a bit *meh*. Should probably be real language syntax...
	in_c_directive  bool
	pending_c_block bool
	config          Config
	buffer          []u8
	errors          []w.WError
}

pub fn (l &Lexer) error(msg string, pos w.Pos) {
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

// view returns the `buffer` bytes from `pos.index` to, and including, the byte the lexer is at.
// NOTE: careful since the returned string is "borrowed" from `buffer` and *not* NUL terminated.
fn (l &Lexer) view(pos w.Pos) string {
	start := if pos.index < 0 { 0 } else { pos.index }
	buf_len := int(l.buffer.len)
	end := if l.index + 1 > buf_len { buf_len } else { l.index + 1 }
	if end <= start {
		return ''
	}
	return string{str: l.buffer.data + start, len: u32(end - start)}
}

@[inline]
pub fn (l &Lexer) done() bool {
	return l.index >= l.buffer.len
}

pub fn (l &Lexer) lex_all() []token.Token {
	$if @d.time_lexer || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${l.config.wtrace.indent('*')} lexer lex_all took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}

	tokens := []token.Token{cap: int(l.buffer.len) / 4 + 16, @allocator: l.config.allocator} // estimate / preallocate token amount to minimize grow allocations
	keep_ignored := l.config.keep_ignored
	for !l.done() {
		tok := l.lex_token()
		l.prev_kind = tok.kind
		if keep_ignored || !tok.kind.is_ignorable() {
			tokens << tok
		}
	}
	l.lexeme.free()
	return tokens
}

// free frees the lexer's own resources (not the caller supplied `buffer`, and not
// the returned tokens - see `token.free_lexemes`).
pub fn (l &Lexer) free() {
	l.errors.free()
}

// next forwards the lexer by 1 character and returns current character.
@[inline]
pub fn (l &Lexer) next() u8 {
	l.index++
	l.col++
	return l.cur()
}

// match returns `true` if `ch_in` matches `ch_expect`, `false` otherwise.
// if `true` is returned the lexer also forwards to the next character.
pub fn (l &Lexer) match(ch u8, ch_expect u8) bool {
	if ch == ch_expect {
		l.next()
		return true
	}
	return false
}

// cur returns the character currently lexed.
@[inline]
pub fn (l &Lexer) cur() u8 {
	if l.index >= 0 && l.index < int(l.buffer.len) {
		return l.buffer.data[l.index]
	}
	return `\0`
}

@[inline]
pub fn (l &Lexer) peek(n i8) u8 {
	i := l.index + int(n)
	if i >= 0 && i < int(l.buffer.len) {
		return l.buffer.data[i]
	}
	return `\0`
}

pub fn (l &Lexer) lex() token.Token {
	tok := l.lex_token()
	l.prev_kind = tok.kind
	return tok
}

// lex_token lexes the next token.
fn (l &Lexer) lex_token() token.Token {
	if l.pending_c_block {
		l.pending_c_block = false
		return l.c_block()
	}
	src_len := int(l.buffer.len)
	src := l.buffer.data
	for l.index + 1 < src_len {
		// read bytes directly as this loop runs for all bytes between tokens...
		l.index++
		l.col++
		ch := src[l.index]

		// NOTE: keep these above the `match` below for performance reasons...
		if ch == `r` && l.index + 1 < src_len && (src[l.index + 1] == `'` || src[l.index + 1] == `"`) {
			return l.raw_string()
		} else if (ch >= `a` && ch <= `z`) || (ch >= `A` && ch <= `Z`) || ch == `_` {
			return l.identifier()
		} else if ch == ` ` || ch == `\t` || ch == `\r` {
			if !l.config.keep_ignored {
				// whitespace runs are skipped at once without making a token
				i := l.index + 1
				for i < src_len && (src[i] == ` ` || src[i] == `\t` || src[i] == `\r`) {
					i++
				}
				l.col += i - 1 - l.index
				l.index = i - 1
				l.prev_kind = .whitespace
				continue
			}
			pos := l.pos()
			return token.make(.whitespace, l.view(pos), pos)
		} else if ch == `\n` {
			pos := l.pos()
			l.col = 0
			l.line++
			if !l.config.keep_ignored {
				l.prev_kind = .nl
				continue
			}
			return token.make(.nl, '\n', pos)
		} else if ch.is_digit() {
			tok := l.number()
			if tok.kind == .number && !l.validate_number(tok.lexeme, tok.pos) {
				return token.make(.error, '', tok.pos)
			}
			return tok
		} else if is_quote(ch) {
			return l.strings()
		}

		pos := w.Pos{
			input_id: l.config.input_id
			index:    l.index
			line:     l.line
			len:      1
			col:      l.col
		}

		// Single char tokens
		match ch {
			`(` {
				return token.make(.lpar, '(', pos)
			}
			`)` {
				return token.make(.rpar, ')', pos)
			}
			`{` {
				if l.in_c_directive {
					l.in_c_directive = false
					l.pending_c_block = true
				}
				return token.make(.lcbr, '{', pos)
			}
			`}` {
				return token.make(.rcbr, '}', pos)
			}
			`[` {
				return token.make(.lsbr, '[', pos)
			}
			`]` {
				return token.make(.rsbr, ']', pos)
			}
			`;` {
				return token.make(.semicolon, ';', pos)
			}
			`,` {
				return token.make(.comma, ',', pos)
			}
			`#` {
				return token.make(.hash, '#', pos)
			}
			`$` {
				return token.make(.dollar, '$', pos)
			}
			`@` {
				return token.make(.at, '@', pos)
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
				return token.make(.plus, '+', pos)
			}
			`-` {
				if l.match(ch_peek_1, `-`) {
					return token.make(.dash_dash, '--', pos)
				} else if l.match(ch_peek_1, `=`) {
					return token.make(.dash_assign, '-=', pos)
				}
				return token.make(.dash, '-', pos)
			}
			`*` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.star_assign, '*=', pos)
				}
				// reject `**` and `* *`
				n := i8(1)
				for l.peek(n) in [` `, `\t`] {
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
				return token.make(.star, '*', pos)
			}
			`.` {
				if l.match(ch_peek_1, `.`) {
					if l.match(l.peek(1), `.`) {
						return token.make(.ellipsis, '...', pos)
					}
					return token.make(.dot_dot, '..', pos)
				}
				return token.make(.dot, '.', pos)
			}
			`=` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.eq, '==', pos)
				}
				return token.make(.assign, '=', pos)
			}
			`!` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.ne, '!=', pos)
				}
				// `!in` (negated membership) - `!` immediately followed by the `in` keyword.
				if ch_peek_1 == `i` && l.peek(2) == `n` && !is_alpha(l.peek(3)) && !l.peek(3).is_digit() {
					l.next() // consume `i`
					l.next() // consume `n`
					return token.make(.not_in, '!in', pos)
				}
				return token.make(.not, '!', pos)
			}
			`:` {
				if l.match(ch_peek_1, `:`) {
					return token.make(.colon_colon, '::', pos)
				}
				if l.match(ch_peek_1, `=`) {
					return token.make(.decl_assign, ':=', pos)
				}
				return token.make(.colon, ':', pos)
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
				return token.make(.gt, '>', pos)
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
				return token.make(.lt, '<', pos)
			}
			`&` {
				if ch_peek_1 == `&` {
					peek_2 := l.peek(2)
					if peek_2 == `=` { // &&=
						l.next() // consume second &
						l.next() // consume =
						return token.make(.boolean_and_assign, '&&=', pos)
					}
					if peek_2 in [` `, `\n`, `\t`, `\r`, `\0`] {
						// `&& ` - logical AND (whitespace or EOF after second &)
						l.next() // consume second &
						return token.make(.and, '&&', pos)
					}
					// `&&<non-whitespace>` - pointer deref, emit single &
					return token.make(.amp, '&', pos)
				}
				if l.match(ch_peek_1, `=`) { // &=
					return token.make(.and_assign, '&=', pos)
				}
				return token.make(.amp, '&', pos)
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
				return token.make(.pipe, '|', pos)
			}
			`/` {
				if ch_peek_1 == `/` {
					return l.inline_comment()
				} else if ch_peek_1 == `*` {
					return l.block_comment()
				} else if l.match(ch_peek_1, `=`) {
					return token.make(.slash_assign, '/=', pos)
				}
				return token.make(.slash, '/', pos)
			}
			`^` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.xor_assign, '^=', pos)
				}
				return token.make(.xor, '^', pos)
			}
			`~` {
				return token.make(.bit_not, '~', pos)
			}
			`%` {
				if l.match(ch_peek_1, `=`) {
					return token.make(.mod_assign, '%=', pos)
				}
				return token.make(.mod, '%', pos)
			}
			`?` {
				return token.make(.question, '?', pos)
			}
			else {}
		}

		if !l.done() {
			l.error('unexpected char "${ch.ascii_str(l.config.allocator)}"', pos)
			// return token.make(.unknown, ch_ascii, l.pos())
		}
	}
	if l.index < src_len {
		// TODO: have method for this?: past the last byte to avoid `next()` / step
		l.col++
		l.index = src_len
	}
	return token.make(.eof, '', l.pos())
}

pub fn (l &Lexer) strings() token.Token {
	pos := l.pos()
	ch := l.cur()
	is_rune := is_rune_quote(ch)
	if !is_quote(ch) {
		l.error('(${@code.file}:${@code.line}) unexpected start of ${if is_rune { 'rune' } else { 'string' }} "${ch.ascii_str(l.config.allocator)}"', pos)
	}
	quote_start := ch
	for !l.done() {
		ch = l.next()
		l.track_newline(ch)

		// `${ ... }` string interpolation is captured "raw". Later the parser will parse it properly
		if !is_rune && ch == `$` && l.peek(1) == `{` {
			l.next() // `{`
			depth := 1
			for depth > 0 && !l.done() {
				c2 := l.next()
				l.track_newline(c2)
				if is_string_quote(c2) {
					for !l.done() {
						c3 := l.next()
						l.track_newline(c3)
						if c3 == `\\` && (is_quote(l.peek(1)) || l.peek(1) == `\\`) {
							l.next()
							continue
						}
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
			}
			continue
		}

		// handle "\'", '\"', `\``, a trailing escaped backslash like '\\' and `\$`
		if ch == `\\` {
			ch_peek_1 := l.peek(1)
			if is_quote(ch_peek_1) || ch_peek_1 == `\\` || ch_peek_1 == `$` {
				l.next() // escaped char
				continue
			}
		}

		if ch == quote_start {
			if is_rune_quote(ch) {
				return token.make(.rune, l.view(pos), pos)
			}
			return token.make(.string, l.view(pos), pos)
		}
	}
	l.error('(${@code.file}:${@code.line}) unterminated ${if is_rune { 'rune' } else { 'string' }} "${l.view(pos)}"', pos)
	return token.make(.error, '', l.pos())
}

// raw_string lexes a raw string literal like `r'...'`.
pub fn (l &Lexer) raw_string() token.Token {
	pos := l.pos()
	quote := l.next()
	for !l.done() {
		ch := l.next()
		l.track_newline(ch)
		if ch == quote {
			return token.make(.string, l.view(pos), pos)
		}
	}
	l.error('(${@code.file}:${@code.line}) unterminated raw string "${l.view(pos)}"', pos)
	return token.make(.error, '', l.pos())
}

pub fn (l &Lexer) number() token.Token {
	pos := l.pos()
	ch_cur := l.cur()
	if !ch_cur.is_digit() {
		l.error('(${@code.file}:${@code.line}) unexpected start of number "${ch_cur.ascii_str(l.config.allocator)}"', pos)
	}
	ch_peek_1 := l.peek(1)
	if !is_number(ch_peek_1) || (ch_peek_1 == `.` && l.peek(2) == `.`) {
		return token.make(.number, l.view(pos), pos)
	}
	for !l.done() {
		ch := l.next()
		ch_peek_1 = l.peek(1)
		// `e+` or `e-`
		if ch in c_number_exponent_chars && ch_peek_1 in c_number_sign_chars {
			l.next()
			ch_peek_1 = l.peek(1)
		}
		if !is_number(ch_peek_1) || (ch_peek_1 == `.` && l.peek(2) == `.`) {
			return token.make(.number, l.view(pos), pos)
		}
	}
	l.error('(${@code.file}:${@code.line}) unknown number "${l.view(pos)}"', pos)
	return token.make(.error, '', l.pos())
}

pub fn (l &Lexer) identifier() token.Token {
	// NOTE: currently hottest path of the lexer...
	start := l.index
	pos := w.Pos{
		input_id: l.config.input_id
		index:    start
		line:     l.line
		len:      1
		col:      l.col
	}
	buf := l.buffer.data
	n := int(l.buffer.len)
	i := start + 1
	for i < n {
		c := buf[i]
		if !((c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || c == `_`) {
			break
		}
		i++
	}
	l.col += i - 1 - start
	l.index = i - 1
	lexeme := string{
		str: buf + start
		len: u32(i - start)
	}
	if l.prev_kind == .dollar || l.prev_kind == .at {
		// compile time is always `$<ident>`, even keywords
		match lexeme {
			'load' { l.stats.comptime_load_count++ }
			'code' { l.stats.comptime_code_count++ }
			'import' { l.stats.comptime_import_count++ }
			'c', 'test' { l.in_c_directive = l.prev_kind == .dollar }
			else {}
		}
		return token.make(.ident, lexeme, pos)
	}
	return token.make(token.lookup_ident_kind(lexeme), lexeme, pos)
}

// c_block "parse" the body of a `$c <lib> { ... }` block including the closing `}`.
// TODO: this is a bit *meh* - but aids C gen development, it could/should probably be real language syntax...
pub fn (l &Lexer) c_block() token.Token {
	pos := l.pos()
	l.lexeme.clear() // the only lexeme that is not a direct `view` of the source
	first := true
	line_start := l.index + 1
	for !l.done() {
		ch := l.next()
		if ch == `\n` {
			l.col = 0
			l.line++
			s := line_start
			e := l.index
			for s < e && l.buffer[s].is_space() {
				s++
			}
			for e > s && l.buffer[e - 1].is_space() {
				e--
			}
			if e - s == 1 && l.buffer[s] == `}` {
				return token.make(.string, l.lexeme.clone(l.config.allocator), pos)
			}
			if e > s {
				if !first {
					l.lexeme.write_u8(`\n`)
				}
				first = false
				for j := s; j < e; j++ {
					l.lexeme.write_u8(l.buffer[j])
				}
			}
			line_start = l.index + 1
		}
	}
	s := line_start
	e := int(l.buffer.len)
	for s < e && l.buffer[s].is_space() {
		s++
	}
	for e > s && l.buffer[e - 1].is_space() {
		e--
	}
	if !(e - s == 1 && l.buffer[s] == `}`) {
		l.error('(${@code.file}:${@code.line}) block is missing a closing `}` (`}` needs to be on a separate line)', pos)
	}
	return token.make(.string, l.lexeme.clone(l.config.allocator), pos)
}

pub fn (l &Lexer) inline_comment() token.Token {
	pos := l.pos()
	ch_cur := l.cur()
	if ch_cur != `/` {
		l.error('(${@code.file}:${@code.line}) unexpected start of inline comment "${ch_cur.ascii_str(l.config.allocator)}"', pos)
	} else if l.peek(1) != `/` {
		l.error('(${@code.file}:${@code.line}) unexpected 2nd start of inline comment "${l.peek(1).ascii_str(l.config.allocator)}"', pos)
	}
	// terminate before next newline, or at end of input (which may be a comment)
	buf := l.buffer.data
	n := int(l.buffer.len)
	i := l.index + 2
	for i < n && buf[i] != `\n` {
		i++
	}
	if i - 1 > l.index {
		l.col += i - 1 - l.index
		l.index = i - 1
	}
	return token.make(.comment, l.view(pos), pos)
}

pub fn (l &Lexer) block_comment() token.Token {
	pos := l.pos()
	balance := 0
	ch_cur := l.cur()
	if ch_cur != `/` {
		l.error('(${@code.file}:${@code.line}) unexpected 1st char of start block comment "${ch_cur.ascii_str(l.config.allocator)}"', pos)
	}
	if !l.match(l.peek(1), `*`) {
		l.error('(${@code.file}:${@code.line}) unexpected 2nd char of start block comment "${l.peek(1).ascii_str(l.config.allocator)}"', pos)
	}
	balance++
	for !l.done() {
		ch := l.next()
		l.track_newline(ch)

		if ch == `/` && l.match(l.peek(1), `*`) {
			balance++
		}

		if ch == `*` && l.match(l.peek(1), `/`) {
			balance--
			if balance == 0 {
				return token.make(.comment, l.view(pos), pos)
			}
		}
	}
	l.error('(${@code.file}:${@code.line}) unbalanced block comment "${l.view(pos)}"', pos)
	return token.make(.error, '', l.pos())
}

pub fn (l &Lexer) track_newline(ch u8) {
	if ch == `\n` {
		l.col = 0
		l.line++
	}
}

@[inline]
pub fn is_alpha(ch u8) bool {
	return ch.is_letter() || ch == `_`
}

@[inline]
pub fn is_number(ch u8) bool {
	return ch.is_hex_digit() || ch in c_number_extra_chars
}

fn (l &Lexer) validate_number(lexeme string, pos w.Pos) bool {
	if lexeme.ends_with('_') {
		l.error('number literal cannot end with "_": "${lexeme}"', pos)
		return false
	}
	is_hex := int(lexeme.len) > 2 && lexeme[0] == `0` && lexeme[1] in [`x`, `X`]
	for i := 1; i < int(lexeme.len); i++ {
		if lexeme[i] == `_` && !(is_hex && i > 2) {
			prev := lexeme[i - 1]
			if prev in c_number_base_chars || prev in c_number_exponent_chars || prev in c_number_sign_chars {
				l.error('"_" cannot follow "${prev.ascii_str(l.config.allocator)}" in number literal: "${lexeme}"', pos)
				return false
			}
		}
	}
	// For hex literals (0x/0X), underscores must separate groups with an even number of hex digits
	if int(lexeme.len) > 2 && lexeme[0] == `0` && lexeme[1] in [`x`, `X`] && lexeme.contains_u8(u8(`_`)) {
		count := 0
		for i := 2; i < int(lexeme.len); i++ {
			if lexeme[i] == `_` {
				if count % 2 != 0 {
					l.error('hex literal groups separated by "_" must have an even number of digits: "${lexeme}"', pos)
					return false
				}
				count = 0
			} else {
				count++
			}
		}
		if count % 2 != 0 {
			l.error('hex literal groups separated by "_" must have an even number of digits: "${lexeme}"', pos)
			return false
		}
	}
	return true
}

@[inline]
pub fn is_quote(ch u8) bool {
	return ch in [`'`, `"`, `\``]
}

@[inline]
pub fn is_string_quote(ch u8) bool {
	return ch in [`'`, `"`]
}

@[inline]
pub fn is_rune_quote(ch u8) bool {
	return ch == `\``
}
