// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// editor.w contains the logic of the playground's code editor.
//
// W syntax highlighting and automatic indentation.
//
// `build.w` compile this source to WebAssembly and `editor.js` call `@[export]` functions/hooks.
//
// All string returns are NUL terminated in `result_buffer` and valid until next call.
$import mem
$import strings
$import w

enum TokenKind {
	unmatched
	comment
	string_lit
	rune_lit
	comptime
	attribute
	number
	identifier
	operator
}

struct Token {
	kind TokenKind
	end  int
}

result_buffer := strings.new_builder(64 * 1024, mem.default_allocator())

fn main() {}

@[export: 'w_editor_highlight']
fn export_highlight(source &u8, len int) &u8 {
	result_buffer.clear()
	write_highlighted(result_buffer, view(source, len))
	return result_cstring()
}

// export_newline_insert returns the text Enter inserts after `line`, the text before the cursor in its line.
// `next_char` is the character after the cursor, or `0`. The cursor goes before a second newline in the text.
@[export: 'w_editor_newline_insert']
fn export_newline_insert(line &u8, len int, next_char int) &u8 {
	result_buffer.clear()
	write_newline_insert(result_buffer, view(line, len), next_char)
	return result_cstring()
}

// export_reindent returns `lines` with a tab added to all non-empty lines, or with `is_outdent` one removed.
@[export: 'w_editor_reindent']
fn export_reindent(lines &u8, len int, is_outdent bool) &u8 {
	result_buffer.clear()
	write_reindented(result_buffer, view(lines, len), is_outdent)
	return result_cstring()
}

// export_is_brace_outdent returns `true` if a `}` typed after `line`, the text before the cursor, replaces a tab.
@[export: 'w_editor_is_brace_outdent']
fn export_is_brace_outdent(line &u8, len int) bool {
	text := view(line, len)
	for i in 0..int(text.len) {
		if text[i] != `\t` {
			return false
		}
	}
	return text.len > 0
}

fn view(p &u8, len int) string {
	return string{str: p, len: u32(len)}
}

fn slice(s string, start int, end int) string {
	return string{str: s.str + start, len: u32(end - start)}
}

fn result_cstring() &u8 {
	result_buffer.write_byte(0)
	return &u8(result_buffer.data)
}

fn write_newline_insert(out strings.Builder, line string, next_char int) {
	indent_end := 0
	for indent_end < int(line.len) && is_space(line[indent_end]) {
		indent_end++
	}
	last := int(line.len) - 1
	for last >= 0 && is_space(line[last]) {
		last--
	}
	opens_block := last >= 0 && (line[last] == `{` || line[last] == `(` || line[last] == `[`)
	closes_block_next := next_char == `}` || next_char == `)` || next_char == `]`
	indentation := slice(line, 0, indent_end)
	out.write_byte(`\n`)
	out.write_string(indentation)
	if opens_block {
		out.write_byte(`\t`)
		if closes_block_next {
			out.write_byte(`\n`)
			out.write_string(indentation)
		}
	}
}

fn write_reindented(out strings.Builder, lines string, is_outdent bool) {
	n := int(lines.len)
	for i in 0..n {
		is_line_start := i == 0 || lines[i - 1] == `\n`
		if is_line_start && is_outdent && lines[i] == `\t` {
			continue
		}
		if is_line_start && !is_outdent && lines[i] != `\n` {
			out.write_byte(`\t`)
		}
		out.write_byte(lines[i])
	}
}

fn write_highlighted(out strings.Builder, source string) {
	n := int(source.len)
	plain_start := 0
	pos := 0
	for pos < n {
		token := match_token(source, pos)
		if token.kind == .unmatched {
			pos++
			continue
		}
		write_escaped(out, slice(source, plain_start, pos))
		write_token(out, source, pos, token)
		pos = token.end
		plain_start = pos
	}
	write_escaped(out, slice(source, plain_start, n))
}

fn write_token(out strings.Builder, source string, start int, token Token) {
	text := slice(source, start, token.end)
	match token.kind {
		.comment { write_span(out, 'comment', text) }
		.string_lit {
			if text[0] == `c` {
				write_span(out, 'esc', 'c')
				write_string_literal(out, slice(text, 1, int(text.len)))
			} else {
				write_string_literal(out, text)
			}
		}
		.rune_lit { write_span(out, 'str', text) }
		.comptime { write_span(out, 'comptime', text) }
		.attribute { write_span(out, 'attr', text) }
		.number { write_span(out, 'num', text) }
		.identifier { write_identifier(out, source, token.end, text) }
		.operator { write_span(out, 'op', text) }
		.unmatched { panic('(${@code.file}:${@code.line}) unexpected unmatched token') }
	}
}

fn write_identifier(out strings.Builder, source string, end int, identifier string) {
	if identifier in w.c_keywords {
		write_span(out, 'kw', identifier)
	} else if w.is_primitive_type_ident(identifier) || w.is_complex_type_ident(identifier) {
		write_span(out, 'type', identifier)
	} else if is_call_at(source, end) {
		write_span(out, if identifier in w.c_builtin_fn_idents { 'builtin' } else { 'fn' }, identifier)
	} else if identifier[0] >= `A` && identifier[0] <= `Z` {
		write_span(out, 'type', identifier)
	} else {
		write_escaped(out, identifier)
	}
}

// is_call_at returns `true` if `(` or `.<` follows position `pos` of `source`, after spaces.
fn is_call_at(source string, pos int) bool {
	n := int(source.len)
	next := pos
	for next < n && is_space(source[next]) {
		next++
	}
	return next < n && (source[next] == `(` || (source[next] == `.` && next + 1 < n && source[next + 1] == `<`))
}

fn write_string_literal(out strings.Builder, literal string) {
	n := int(literal.len)
	plain_start := 0
	pos := 0
	for pos < n {
		if literal[pos] == `\\` && pos + 1 < n {
			write_string_run(out, literal, plain_start, pos)
			escape_end := string_escape_end(literal, pos)
			write_span(out, 'esc', slice(literal, pos, escape_end))
			pos = escape_end
			plain_start = pos
		} else if literal[pos] == `$` && pos + 1 < n && literal[pos + 1] == `{` {
			write_string_run(out, literal, plain_start, pos)
			brace_depth := 0
			close_pos := pos + 1
			for close_pos < n {
				if literal[close_pos] == `{` {
					brace_depth++
				} else if literal[close_pos] == `}` {
					brace_depth--
					if brace_depth == 0 {
						break
					}
				}
				close_pos++
			}
			write_span(out, 'interp', '\${')
			write_highlighted(out, slice(literal, pos + 2, close_pos))
			write_span(out, 'interp', if close_pos < n { '}' } else { '' })
			pos = close_pos + 1
			plain_start = pos
		} else {
			pos++
		}
	}
	write_string_run(out, literal, plain_start, n)
}

fn write_string_run(out strings.Builder, literal string, start int, end int) {
	if start < end {
		write_span(out, 'str', slice(literal, start, end))
	}
}

fn string_escape_end(literal string, backslash_pos int) int {
	n := int(literal.len)
	if literal[backslash_pos + 1] == `x` && backslash_pos + 2 < n && is_hex_digit(literal[backslash_pos + 2]) {
		end := backslash_pos + 3
		return if end < n && is_hex_digit(literal[end]) { end + 1 } else { end }
	}
	return utf8_char_end(literal, backslash_pos + 1)
}

fn write_span(out strings.Builder, token_class string, text string) {
	out.write_string('<span class="t-')
	out.write_string(token_class)
	out.write_string('">')
	write_escaped(out, text)
	out.write_string('</span>')
}

fn write_escaped(out strings.Builder, text string) {
	for i in 0..int(text.len) {
		ch := text[i]
		if ch == `&` {
			out.write_string('&amp;')
		} else if ch == `<` {
			out.write_string('&lt;')
		} else if ch == `>` {
			out.write_string('&gt;')
		} else {
			out.write_byte(ch)
		}
	}
}

fn match_token(source string, pos int) Token {
	n := int(source.len)
	ch := source[pos]
	next := if pos + 1 < n { source[pos + 1] } else { u8(0) }
	if ch == `/` && (next == `/` || next == `*`) {
		return Token{kind: .comment, end: comment_end(source, pos)}
	}
	if ch == `'` || ch == `"` {
		return Token{kind: .string_lit, end: quoted_end(source, pos)}
	}
	if ch == `c` && next == `'` {
		return Token{kind: .string_lit, end: quoted_end(source, pos + 1)}
	}
	if ch == `\`` {
		return Token{kind: .rune_lit, end: quoted_end(source, pos)}
	}
	if ch == `$` && is_ident_start(next) {
		return Token{kind: .comptime, end: scan_while(source, pos + 2, is_ident_char)}
	}
	if ch == `@` && next == `[` {
		end := pos + 2
		for end < n && source[end] != `]` && source[end] != `\n` {
			end++
		}
		return Token{
			kind: .attribute
			end:  if end < n && source[end] == `]` { end + 1 } else { end }
		}
	}
	if ch == `@` && is_ident_start(next) {
		return Token{kind: .attribute, end: scan_while(source, pos + 2, is_ident_or_dot_char)}
	}
	if is_digit(ch) {
		return Token{kind: .number, end: number_end(source, pos)}
	}
	if is_ident_start(ch) {
		return Token{kind: .identifier, end: scan_while(source, pos + 1, is_ident_char)}
	}
	end := operator_end(source, pos)
	return Token{
		kind: if end > pos { .operator } else { .unmatched }
		end:  end
	}
}

fn comment_end(source string, pos int) int {
	n := int(source.len)
	end := pos + 2
	if source[pos + 1] == `/` {
		for end < n && source[end] != `\n` {
			end++
		}
		return end
	}
	for end + 1 < n {
		if source[end] == `*` && source[end + 1] == `/` {
			return end + 2
		}
		end++
	}
	return n
}

// quoted_end returns the end of the quoted literal opening at `open_pos`, it ends at its line end if unterminated.
fn quoted_end(source string, open_pos int) int {
	n := int(source.len)
	quote := source[open_pos]
	end := open_pos + 1
	for end < n {
		ch := source[end]
		if ch == `\\` && end + 1 < n && source[end + 1] != `\n` {
			end = utf8_char_end(source, end + 1)
		} else if ch == quote || ch == `\\` || ch == `\n` {
			break
		} else {
			end++
		}
	}
	return if end < n && source[end] == quote { end + 1 } else { end }
}

fn number_end(source string, pos int) int {
	n := int(source.len)
	if source[pos] == `0` && pos + 2 < n {
		prefix := source[pos + 1]
		digits_end := if prefix == `x` {
			scan_while(source, pos + 2, is_hex_digit_or_underscore)
		} else if prefix == `b` {
			scan_while(source, pos + 2, is_binary_digit_or_underscore)
		} else if prefix == `o` {
			scan_while(source, pos + 2, is_octal_digit_or_underscore)
		} else {
			pos + 2
		}
		if digits_end > pos + 2 {
			return digits_end
		}
	}
	end := scan_while(source, pos + 1, is_digit_or_underscore)
	if end + 1 < n && source[end] == `.` && is_digit(source[end + 1]) {
		end = scan_while(source, end + 2, is_digit_or_underscore)
	}
	if end < n && (source[end] == `e` || source[end] == `E`) {
		exponent_pos := end + 1
		if exponent_pos < n && (source[exponent_pos] == `+` || source[exponent_pos] == `-`) {
			exponent_pos++
		}
		if exponent_pos < n && is_digit(source[exponent_pos]) {
			end = scan_while(source, exponent_pos + 1, is_digit)
		}
	}
	return end
}

// operator_end returns the end of the operator at `pos`, or `pos` if there is none.
fn operator_end(source string, pos int) int {
	n := int(source.len)
	ch := source[pos]
	next := if pos + 1 < n { source[pos + 1] } else { u8(0) }
	if (ch == `:` && (next == `=` || next == `:`)) || (ch == `.` && next == `.`) || (ch == `<` && next == `<`)
		|| (ch == `>` && next == `>`) {
		return pos + 2
	}
	if is_operator_char(ch) {
		return if next == `=` { pos + 2 } else { pos + 1 }
	}
	return if ch == `?` { pos + 1 } else { pos }
}

fn scan_while(source string, start int, is_accepted fn (u8) bool) int {
	end := start
	for end < int(source.len) && is_accepted(source[end]) {
		end++
	}
	return end
}

fn utf8_char_end(source string, pos int) int {
	lead := source[pos]
	char_len := if lead < 0x80 {
		1
	} else if lead < 0xe0 {
		2
	} else if lead < 0xf0 {
		3
	} else {
		4
	}
	return if pos + char_len < int(source.len) { pos + char_len } else { int(source.len) }
}

fn is_space(ch u8) bool {
	return ch == ` ` || ch == `\t` || ch == `\n` || ch == `\r` || ch == 0x0b || ch == 0x0c
}

fn is_digit(ch u8) bool {
	return ch >= `0` && ch <= `9`
}

fn is_digit_or_underscore(ch u8) bool {
	return is_digit(ch) || ch == `_`
}

fn is_hex_digit(ch u8) bool {
	return is_digit(ch) || (ch >= `a` && ch <= `f`) || (ch >= `A` && ch <= `F`)
}

fn is_hex_digit_or_underscore(ch u8) bool {
	return is_hex_digit(ch) || ch == `_`
}

fn is_binary_digit_or_underscore(ch u8) bool {
	return ch == `0` || ch == `1` || ch == `_`
}

fn is_octal_digit_or_underscore(ch u8) bool {
	return (ch >= `0` && ch <= `7`) || ch == `_`
}

fn is_ident_start(ch u8) bool {
	return (ch >= `a` && ch <= `z`) || (ch >= `A` && ch <= `Z`) || ch == `_`
}

fn is_ident_char(ch u8) bool {
	return is_ident_start(ch) || is_digit(ch)
}

fn is_ident_or_dot_char(ch u8) bool {
	return is_ident_char(ch) || ch == `.`
}

fn is_operator_char(ch u8) bool {
	return match ch {
		`-`, `+`, `*`, `/`, `%`, `&`, `|`, `^`, `!`, `=`, `<`, `>` { true }
		else { false }
	}
}
