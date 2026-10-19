// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

import encoding.utf8
import strings
import w
import w.types

// `// w:fmt off` disables formatting; `// w:fmt on` re-enables it.
pub const c_wfmt_off = 'w:fmt off'
pub const c_wfmt_on = 'w:fmt on'

pub const c_indent = '\t'

pub const c_max_line_width = 120

pub struct Comment {
pub mut:
	pos      w.Pos
	text     string // raw lexeme including `//` / `/* */`
	is_block bool   // `true` for `/* ... */`, `false` for `// ...`
}

struct WfmtSpan {
	start int
	end   int
}

pub struct Fmt {
mut:
	indent            int
	comments          []Comment // collected from `AST.comments`
	comment_idx       int       // cursor into `comments`
	source            []u8      // raw source buffer
	newlines          []int     // byte index of every `\n` in `source`
	wfmt_spans        []WfmtSpan
	wfmt_until_index  int // byte index
	last_emitted_line int // source line num
	last_was_alias    bool
	last_was_block    bool
	col               int // chars already on the current line before the expr being formatted
	force_inline      bool
}

// raw_has_single_quote returns `true` if `raw` contains an unescaped `'`.
fn raw_has_single_quote(raw string) bool {
	for i := 0; i < raw.len; i++ {
		if raw[i] == `\\` {
			i++
			continue
		}
		if raw[i] == `'` {
			return true
		}
	}
	return false
}

// inter_part returns literal part `i` of `e` (prioritizing `raw` if available).
fn (f &Fmt) inter_part(e StringInterLitExpr, i int) string {
	if raw := e.raws[i] {
		return raw
	}
	d := if e.delim.len > 0 { e.delim[0] } else { u8(`'`) }
	return escape_string_value(e.values[i] or { '' }, d)
}

fn escape_string_value(value string, delim u8) string {
	mut sb := strings.new_builder(value.len + 8)
	defer { unsafe { sb.free() } }
	for i := 0; i < value.len; i++ {
		c := value[i]
		if c >= 0x80 {
			seq_len := utf8_char_len(c)
			if seq_len > 1 && i + seq_len <= value.len
				&& utf8.validate(unsafe { &u8(value.str) + i }, seq_len) {
				sb.write_string(value.substr(i, i + seq_len))
				i += seq_len - 1
			} else {
				sb.write_string('\\x')
				sb.write_string(c.hex())
			}
			continue
		}
		match c {
			92 {
				sb.write_string('\\\\') // `\`
			}
			10 {
				sb.write_string('\\n')
			}
			9 {
				sb.write_string('\\t')
			}
			13 {
				sb.write_string('\\r')
			}
			11 {
				sb.write_string('\\v')
			}
			12 {
				sb.write_string('\\f')
			}
			0 {
				sb.write_string('\\0')
			}
			else {
				if c < 32 || c == 127 {
					// invisible / control byte (e.g. ESC 0x1b) -> `\xHH`
					sb.write_string('\\x')
					sb.write_string(c.hex())
				} else {
					if c == delim {
						sb.write_u8(92)
					}
					sb.write_u8(c)
				}
			}
		}
	}
	return sb.str()
}

// comment_text returns the printable text of `c`.
fn (f &Fmt) comment_text(c Comment) string {
	if c.is_block {
		return c.text
	}
	return c.text.trim_right(' \t')
}

// leading writes any "pending" comments positioned before source `index`, one per line at `indents`.
fn (mut f Fmt) leading(index int, indents string) string {
	mut sb := strings.new_builder(64)
	defer { unsafe { sb.free() } }
	for f.comment_idx < f.comments.len && f.comments[f.comment_idx].pos.index < index {
		c := f.comments[f.comment_idx]
		if span := f.wfmt_span_for(c.pos.index) {
			if span.start >= f.wfmt_until_index {
				if f.last_emitted_line > 0 && f.line_at(span.start) - f.last_emitted_line >= 2 {
					sb.write_string('\n')
				}
				sb.write_string(f.as_is(span))
				f.wfmt_until_index = span.end
				f.last_emitted_line = f.line_at(span.end)
			}
			f.comment_idx++
			continue
		}
		if f.last_emitted_line > 0 && c.pos.line - f.last_emitted_line >= 2 {
			sb.write_string('\n')
		}
		sb.write_string('${indents}${f.comment_text(c)}\n')
		f.last_emitted_line = f.line_at(c.pos.index + c.text.len)
		f.comment_idx++
	}
	return sb.str()
}

// wfmt_span_for returns the `w:fmt off` region containing source `index`, if any.
fn (f &Fmt) wfmt_span_for(index int) ?WfmtSpan {
	for span in f.wfmt_spans {
		if index >= span.start && index < span.end {
			return span
		}
	}
	return none
}

// as_is returns the raw source in the span discribed by `span`.
fn (f &Fmt) as_is(span WfmtSpan) string {
	return f.source[span.start..span.end].bytestr().trim_right('\n') + '\n'
}

fn (mut f Fmt) build_wfmt_spans() {
	mut off := -1
	for c in f.comments {
		if c.is_block {
			continue
		}
		directive := c.text.trim_string_left('//').trim_space()
		if directive == c_wfmt_off {
			if off < 0 {
				off = f.line_start(c.pos.index)
			}
		} else if directive == c_wfmt_on {
			if off >= 0 {
				f.wfmt_spans << WfmtSpan{
					start: off
					end:   f.line_end(c.pos.index)
				}
				off = -1
			}
		}
	}
	if off >= 0 { // `w:fmt off` with no matching `w:fmt on`
		f.wfmt_spans << WfmtSpan{
			start: off
			end:   f.source.len
		}
	}
}

// line_start returns the byte index of the first character on the line containing `index`.
// `index` is clamped to the source length so callers without a source buffer (e.g. the CAT's
// orphaned-node debug dump) degrade gracefully instead of indexing out of range.
fn (f &Fmt) line_start(index int) int {
	mut i := if index > f.source.len { f.source.len } else { index }
	for i > 0 && f.source[i - 1] != `\n` {
		i--
	}
	return i
}

// line_end returns the byte index of the newline ending the line containing `index` (or source end).
fn (f &Fmt) line_end(index int) int {
	mut i := index
	for i < f.source.len && f.source[i] != `\n` {
		i++
	}
	return i
}

fn (mut f Fmt) build_newline_cache() {
	f.newlines.clear()
	for i, c in f.source {
		if c == `\n` {
			f.newlines << i
		}
	}
}

// line_at returns the source line number of byte `index`.
fn (f &Fmt) line_at(index int) int {
	// count the newlines before `index` by binary search
	mut lo := 0
	mut hi := f.newlines.len
	for lo < hi {
		mid := (lo + hi) / 2
		if f.newlines[mid] < index {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo + 1
}

// is_fn_keyword_at returns `true` if the source at `index` is the `fn` keyword
fn (f &Fmt) is_fn_keyword_at(index int) bool {
	if index < 0 || index + 1 >= f.source.len {
		return false
	}
	if f.source[index] != `f` || f.source[index + 1] != `n` {
		return false
	}
	after := f.source[index + 2] or { ` ` }
	return !is_ident_continue(after)
}

// is_source_blank_before returns `true` when the source has a blank line directly above the statement at `index`
fn (f &Fmt) is_source_blank_before(index int) bool {
	if index <= 0 || index > f.source.len {
		return false
	}
	mut ls := f.line_start(index)
	// inline with its block opener (e.g. `{ return a }`): no blank-line concept applies.
	if f.source[ls..index].bytestr().trim_space() != '' {
		return false
	}
	mut blanks := 0
	for ls > 0 {
		prev_end := ls - 1 // the `\n` ending the previous line
		prev_start := f.line_start(prev_end)
		line := f.source[prev_start..prev_end].bytestr().trim_space()
		if line == '' {
			blanks++
			ls = prev_start
			continue
		}
		if blanks == 0 {
			return false
		}
		// a leading comment above keeps an intentional blank below it.
		if line.starts_with('//') {
			return true
		}
		// first item in a block: the opener line ends with `{`.
		return !line.ends_with('{')
	}
	return false
}

// stmt_start_index returns the source byte index where statement `id` begins.
// stmt_start_index ignores any leading `@[...]` attribute lines.
fn (f &Fmt) stmt_start_index(a &AST, id StmtId) int {
	stmt := a.stmt(id)
	mut has_attributes := false
	if stmt is UnionOrStructDeclStmt {
		has_attributes = !stmt.attributes.is_empty()
	} else if stmt is DeclStmt {
		value := a.expr(stmt.value)
		if value is FnExpr {
			has_attributes = !value.attributes.is_empty()
		}
	}
	if has_attributes {
		mut ls := f.line_start(stmt.pos.index)
		for ls > 0 {
			prev_start := f.line_start(ls - 1)
			if f.source[prev_start..ls - 1].bytestr().trim_space().starts_with('@[') {
				ls = prev_start
			} else {
				break
			}
		}
		return ls
	}
	is_pub := match stmt {
		DeclStmt, UnionOrStructDeclStmt, EnumDeclStmt, AliasDeclStmt { stmt.is_pub }
		else { false }
	}
	if is_pub {
		return f.line_start(stmt.pos.index)
	}
	return stmt.pos.index
}

fn (f &Fmt) stmt_end_line(a &AST, id StmtId) int {
	stmt := a.stmt(id)
	mut end := stmt.pos.index + stmt.pos.len
	if stmt is DeclStmt {
		value := a.expr(stmt.value)
		if value is FnExpr && !value.foreign.present {
			end = f.block_end(a, value.body, end)
		}
	} else if stmt is ForStmt {
		end = f.block_end(a, stmt.body, end)
	} else if stmt is ExprStmt {
		expr := a.expr(stmt.expr)
		if expr is IfExpr {
			mut block := expr.body
			if expr.else != c_nothing {
				block = expr.else
			} else if expr.elseif.len > 0 {
				block = expr.elseif.last().body
			}
			end = f.block_end(a, block, end)
		}
	}
	return f.line_at(end)
}

fn (f &Fmt) block_end(a &AST, block StmtId, fallback int) int {
	body := a.stmt(block)
	if body is BlockStmt {
		return body.pos.index + body.pos.len
	}
	return fallback
}

fn (f &Fmt) is_init_single_source_line(start int) bool {
	if start < 0 || start >= f.source.len {
		return false
	}
	mut i := start
	for i < f.source.len && f.source[i] != `{` {
		if f.source[i] == `\n` {
			return false
		}
		i++
	}
	mut depth := 0
	for i < f.source.len {
		match f.source[i] {
			`{` {
				depth++
			}
			`}` {
				depth--
				if depth == 0 {
					return true
				}
			}
			`\n` {
				return false
			}
			else {}
		}
		i++
	}
	return false
}

fn (f &Fmt) init_inline(start int, inline string) bool {
	if f.force_inline {
		return true
	}
	return f.is_init_single_source_line(start) && f.col + inline.len <= c_max_line_width
}

fn (f &Fmt) is_call_args_single_source_line(start int) bool {
	if start < 0 || start >= f.source.len {
		return false
	}
	mut depth := 0
	for i := start; i < f.source.len; i++ {
		match f.source[i] {
			`\n` {
				return false
			}
			`(` {
				depth++
			}
			`)` {
				if depth == 0 {
					return true
				}
				depth--
			}
			else {}
		}
	}
	return false
}

fn (mut f Fmt) call_named_args_multiline(a &AST, e CallExpr, kv UnionOrStructInitExpr, targs string) string {
	col := f.col
	field_indent := c_indent.repeat(f.indent + 1)
	mut keys := []string{cap: kv.fields.len}
	for kv_pairs in kv.fields {
		keys << f.expr(a, kv_pairs.key)
	}
	mut max_key := 0
	for key in keys {
		if key.len > max_key {
			max_key = key.len
		}
	}
	mut sb := strings.new_builder(64)
	defer { unsafe { sb.free() } }
	sb.write_string('${f.expr(a, e.callee)}${targs}(')
	prev_inline := f.force_inline
	f.force_inline = true
	for i in 0 .. e.args.len - 1 {
		if i > 0 {
			sb.write_string(', ')
		}
		sb.write_string(f.expr(a, e.args[i]))
	}
	f.force_inline = prev_inline
	if e.args.len > 1 {
		sb.write_string(',')
	}
	sb.write_string('\n')
	for i, kv_pairs in kv.fields {
		key_pos := a.expr(kv_pairs.key).pos_bug()
		// keep comments between named arguments
		sb.write_string(f.leading(key_pos.index, field_indent))
		pad := ' '.repeat(max_key - keys[i].len + 1)
		f.col = field_indent.len + keys[i].len + 1 + pad.len
		// nested blocks indent relative to the named arguments
		f.indent++
		value := f.expr(a, kv_pairs.value)
		f.indent--
		sb.write_string('${field_indent}${keys[i]}:${pad}${value}${f.trailing(key_pos.line)}\n')
	}
	sb.write_string('${f.indents()})')
	f.col = col
	return sb.str()
}

fn (mut f Fmt) inline_block(a &AST, block StmtId) ?string {
	body := a.stmt(block)
	if body is BlockStmt && body.body.len == 1 && f.is_init_single_source_line(body.pos.index)
		&& !f.has_comment_in(body.pos.index, body.pos.index + body.pos.len) {
		inner := a.stmt(body.body[0])
		match inner {
			ExprStmt {
				return '{ ${f.expr(a, inner.expr)} }'
			}
			ReturnStmt {
				if inner.expr == c_nothing {
					return '{ return }'
				}
				return '{ return ${f.expr(a, inner.expr)} }'
			}
			BreakStmt {
				return if inner.label != '' { '{ break ${inner.label} }' } else { '{ break }' }
			}
			ContinueStmt {
				return if inner.label != '' { '{ continue ${inner.label} }' } else { '{ continue }' }
			}
			else {}
		}
	}
	return none
}

fn (mut f Fmt) branch_body(a &AST, block StmtId, allow_inline bool) string {
	if allow_inline {
		if inline := f.inline_block(a, block) {
			return inline
		}
	}
	return f.walk(a, block).trim_left(' \t').trim_right('\n')
}

// gcd returns the Greatest Common Divisor of `a` and `b` (`gcd(0, n) == n`).
fn gcd(a int, b int) int {
	return if b == 0 { a } else { gcd(b, a % b) }
}

fn (mut f Fmt) array_entry(a &AST, id ExprId, elem_type types.Type) string {
	if field := enum_value_shorthand(a, id, elem_type) {
		return field
	}
	return f.expr(a, strip_redundant_cast(a, id, elem_type))
}

// array_line_counts returns the number of `exprs` on each distinct source line.
fn (f &Fmt) array_line_counts(a &AST, exprs []ExprId) []int {
	mut counts := []int{}
	mut cur_line := -1
	for ex in exprs {
		line := f.line_at(a.expr(ex).pos_bug().index)
		if line != cur_line {
			counts << 0
			cur_line = line
		}
		counts[counts.len - 1]++
	}
	return counts
}

// all_numeric returns `true` if every element of `els` is a number literal.
fn all_numeric(els []string) bool {
	for s in els {
		if s == '' {
			return false
		}
		for c in s {
			if !c.is_hex_digit() && c !in [`x`, `X`, `o`, `b`, `_`, `.`, `-`, `+`] {
				return false
			}
		}
	}
	return true
}

// array_fit returns how many of the widest element in `els` fit on one grid row at 120 cols.
fn (f &Fmt) array_fit(els []string) int {
	mut max_w := 1
	for s in els {
		if s.len > max_w {
			max_w = s.len
		}
	}
	avail := c_max_line_width - (f.indent + 1) // grid rows are one level deeper
	fit := avail / (max_w + 2) // `, ` between elements
	return if fit < 1 { 1 } else { fit }
}

// array_pick_cols picks the grid column count.
fn (f &Fmt) array_pick_cols(counts []int, els []string) int {
	if counts.len > 1 {
		mut g := 0
		for c in counts {
			g = gcd(g, c)
		}
		if g > 1 || !all_numeric(els) {
			return if g < 1 { 1 } else { g }
		}
	}
	fit := f.array_fit(els)
	mut cols := 1
	for d := 1; d <= fit && d <= els.len; d++ {
		if els.len % d == 0 {
			cols = d
		}
	}
	return cols
}

// array_grid layout `els` as `cols` (wide) rows.
fn (f &Fmt) array_grid(els []string, cols int, open string, close string) string {
	elem_indent := c_indent.repeat(f.indent + 1)
	mut sb := strings.new_builder(128)
	defer { unsafe { sb.free() } }
	sb.write_string('${open}\n')
	for i, s in els {
		if i % cols == 0 {
			sb.write_string(elem_indent)
		}
		sb.write_string('${s},')
		if (i + 1) % cols == 0 || i == els.len - 1 {
			sb.write_string('\n')
		} else {
			sb.write_string(' ')
		}
	}
	sb.write_string('${c_indent.repeat(f.indent)}${close}')
	return sb.str()
}

fn (mut f Fmt) array_commented(a &AST, exprs []ExprId, els []string, open string, close string, open_index int, close_index int) string {
	elem_indent := c_indent.repeat(f.indent + 1)
	f.last_emitted_line = f.line_at(open_index)
	mut sb := strings.new_builder(128)
	defer { unsafe { sb.free() } }
	sb.write_string('${open}\n')
	for i, s in els {
		index := a.expr(exprs[i]).pos_bug().index
		line := f.line_at(index)
		if i == 0 || f.line_at(a.expr(exprs[i - 1]).pos_bug().index) != line {
			sb.write_string(f.leading(index, elem_indent))
			sb.write_string(elem_indent)
		}
		sb.write_string('${s},')
		if i == els.len - 1 || f.line_at(a.expr(exprs[i + 1]).pos_bug().index) != line {
			sb.write_string('${f.trailing(line)}\n')
			f.last_emitted_line = line
		} else {
			sb.write_string(' ')
		}
	}
	sb.write_string(f.leading(close_index, elem_indent))
	sb.write_string('${c_indent.repeat(f.indent)}${close}')
	return sb.str()
}

// literal_close returns the source index of the bracket closing the array literal starting at
// `start` (the `]` of `[...]`, the `}` of a fixed `[N]T{...}`), or `-1`.
fn (f &Fmt) literal_close(start int, is_fixed bool) int {
	mut i := start
	if is_fixed {
		// the `{` after the `[N]T` type
		mut depth := 0
		for i < f.source.len {
			c := f.source[i]
			if c == `[` {
				depth++
			} else if c == `]` {
				depth--
			} else if c == `{` && depth == 0 {
				break
			}
			i++
		}
	}
	return f.group_close(i)
}

// group_close returns the source index of the bracket closing the one at `open`, skipping strings, runes and comments, or `-1`.
fn (f &Fmt) group_close(open int) int {
	src := f.source
	mut depth := 0
	mut i := open
	for i < src.len {
		c := src[i]
		if c == `(` || c == `[` || c == `{` {
			depth++
		} else if c == `)` || c == `]` || c == `}` {
			depth--
			if depth == 0 {
				return i
			}
		} else if c == `'` || c == `"` || c == `\`` {
			i = f.quoted_end(i)
			continue
		} else if c == `/` && i + 1 < src.len && src[i + 1] == `/` {
			for i < src.len && src[i] != `\n` {
				i++
			}
			continue
		} else if c == `/` && i + 1 < src.len && src[i + 1] == `*` {
			i += 2
			for i + 1 < src.len && !(src[i] == `*` && src[i + 1] == `/`) {
				i++
			}
			i += 2
			continue
		}
		i++
	}
	return -1
}

// quoted_end returns the source index after the string or rune literal starting at `start`, including its `${...}` interpolations.
fn (f &Fmt) quoted_end(start int) int {
	src := f.source
	quote := src[start]
	mut i := start + 1
	for i < src.len {
		c := src[i]
		if c == `\\` {
			i += 2
			continue
		}
		if c == quote {
			return i + 1
		}
		if c == `$` && quote != `\`` && i + 1 < src.len && src[i + 1] == `{` {
			end := f.group_close(i + 1)
			if end < 0 {
				return src.len
			}
			i = end + 1
			continue
		}
		i++
	}
	return i
}

// for_header returns the `for ...` part (without the body block) for a `ForStmt`.
fn (mut f Fmt) for_header(a &AST, stmt ForStmt) string {
	match stmt.style {
		.for_in_range {
			return 'for ${stmt.ident} in ${f.expr(a, stmt.cond)}..${f.expr(a, stmt.incr)}'
		}
		.for_in_array {
			idents := if stmt.key_ident != '' {
				'${stmt.key_ident}, ${stmt.ident}'
			} else {
				stmt.ident
			}
			return 'for ${idents} in ${f.expr(a, stmt.cond)}'
		}
		.while {
			cond := a.expr(stmt.cond)
			// the infinite loop `for {}` stores a synthetic `true` condition.
			if cond is BasicLitExpr && cond.value == 'true' {
				return 'for'
			}
			return 'for ${f.expr(a, stmt.cond)}'
		}
		.for {
			init := if stmt.init != c_nothing { f.walk(a, stmt.init).trim('\n\t ') } else { '' }
			cond := if stmt.cond != c_nothing { f.expr(a, stmt.cond) } else { '' }
			incr := if stmt.incr != c_nothing { f.for_incr(a, stmt.incr) } else { '' }
			return 'for ${init}; ${cond}; ${incr}'
		}
	}
}

// for_incr returns the loop increment, (un)sugaring `i = i + 1` / `i = i - 1` to `i++` / `i--`.
fn (mut f Fmt) for_incr(a &AST, incr ExprId) string {
	return f.expr(a, incr)
}

// braced_body returns a `for` loop body (`BlockStmt` without scope) wrapped in `{ ... }`.
fn (mut f Fmt) braced_body(a &AST, body StmtId, indents string) string {
	inner := f.walk(a, body)
	if inner.trim_space() == '' {
		return '{}'
	}
	return '{\n${inner}${indents}}'
}

fn is_ident_continue(c u8) bool {
	return c == `_` || (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`)
}

fn (mut f Fmt) consume_comments_until(index int) {
	for f.comment_idx < f.comments.len && f.comments[f.comment_idx].pos.index < index {
		f.comment_idx++
	}
}

fn (f &Fmt) has_comment_in(lo int, hi int) bool {
	for c in f.comments {
		if c.pos.index >= lo && c.pos.index < hi {
			return true
		}
	}
	return false
}

fn (f &Fmt) line_has_interior_comment(start int) bool {
	end := f.line_end(start)
	mut i := start
	mut comment_seen := false
	for i < end {
		c := f.source[i]
		if c == ` ` || c == `\t` {
			i++
			continue
		}
		if c == `/` && i + 1 < end && f.source[i + 1] == `/` {
			break // EOL `//` line comment
		}
		if c == `/` && i + 1 < end && f.source[i + 1] == `*` {
			comment_seen = true
			i += 2
			for i + 1 < end && !(f.source[i] == `*` && f.source[i + 1] == `/`) {
				i++
			}
			i += 2
			continue
		}
		if comment_seen {
			return true
		}
		i++
	}
	return false
}

fn (mut f Fmt) line_as_is(start int, indents string) string {
	end := f.line_end(start)
	f.consume_comments_until(end)
	return '${indents}${f.source[start..end].bytestr()}\n'
}

// trailing returns any trailing comment(s) (` // ...` / ` /* ... */`) for source `line`.
fn (mut f Fmt) trailing(line int) string {
	mut sb := strings.new_builder(32)
	defer { unsafe { sb.free() } }
	for f.comment_idx < f.comments.len && f.comments[f.comment_idx].pos.line == line {
		sb.write_string(' ${f.comment_text(f.comments[f.comment_idx])}')
		f.comment_idx++
	}
	return sb.str()
}

// Fmt.format formats `code_ast`. `source` is the source code / buffer the AST was parsed from.
pub fn Fmt.format(code_ast &AST, source []u8) string {
	mut f := Fmt{}
	return f.format(code_ast, source)
}

pub fn (mut f Fmt) format(code_ast &AST, source []u8) string {
	f.comments = code_ast.comments
	f.comment_idx = 0
	f.source = source
	f.build_newline_cache()
	f.build_wfmt_spans()
	mut sb := strings.new_builder(source.len + 64)
	defer { unsafe { sb.free() } }
	for id in code_ast.body {
		sb.write_string(f.walk_seq(code_ast, id))
	}
	// dangling comments after last statement (e.g. trailing comments at EOF)
	sb.write_string(f.leading(f.source.len + 1, ''))
	return sb.str().trim_right('\n')
}

pub fn (mut f Fmt) indents() string {
	return c_indent.repeat(f.indent)
}

fn (mut f Fmt) walk_seq(a &AST, id StmtId) string {
	stmt := a.stmt(id)
	indents := f.indents()
	mut sb := strings.new_builder(128)
	defer { unsafe { sb.free() } }
	is_top_level := f.indent == 0
	is_block := is_top_level && is_block_decl(a, stmt)
	// top-level block declarations are separated by a blank line
	needs_blank := is_top_level && (is_block || f.last_was_block) && f.last_emitted_line > 0
	lead := f.leading(stmt.pos.index, indents)
	if needs_blank && lead != '' && !lead.starts_with('\n') {
		sb.write_string('\n')
	}
	sb.write_string(lead)
	if stmt.pos.index < f.wfmt_until_index {
		return sb.str()
	}
	gap_blank := f.is_source_blank_before(f.stmt_start_index(a, id))
	prev_was_alias := f.last_was_alias
	f.last_was_alias = stmt is AliasDeclStmt
	if gap_blank {
		sb.write_string('\n')
	} else if lead == '' && f.last_emitted_line > 0
		&& (needs_blank || (prev_was_alias && stmt !is AliasDeclStmt)) {
		sb.write_string('\n')
	}
	sb.write_string(f.walk(a, id))
	f.last_emitted_line = f.stmt_end_line(a, id)
	if is_top_level {
		f.last_was_block = is_block
	}
	return sb.str()
}

// is_block_decl returns `true` for "block" declarations (struct, union, enum or fn with a body).
fn is_block_decl(a &AST, stmt Stmt) bool {
	return match stmt {
		UnionOrStructDeclStmt, EnumDeclStmt {
			true
		}
		DeclStmt {
			value := a.expr(stmt.value)
			value is FnExpr && !value.foreign.present
		}
		else {
			false
		}
	}
}

pub fn (mut f Fmt) walk(a &AST, id StmtId) string {
	stmt := a.stmt(id)
	mut indents := f.indents()

	is_simple := match stmt {
		ExprStmt, AssertStmt, PrintStmt, ReturnStmt, BreakStmt, ContinueStmt { true }
		DeclStmt { a.expr(stmt.value) !is FnExpr }
		else { false }
	}
	if is_simple && f.line_has_interior_comment(stmt.pos.index) {
		return f.line_as_is(stmt.pos.index, indents)
	}

	mut sb := strings.new_builder(128)
	defer { unsafe { sb.free() } }
	match stmt {
		BlockStmt {
			f.indent++
			f.last_emitted_line = f.line_at(stmt.pos.index)
			brace_trailing := if stmt.is_scoped { f.trailing(f.line_at(stmt.pos.index)) } else { '' }
			mut body := strings.new_builder(128)
			for st_id in stmt.body {
				body.write_string(f.walk_seq(a, st_id))
			}
			// dangling comment(s) inside block *before* any closing `}`
			dangling := f.leading(stmt.pos.index + stmt.pos.len, f.indents())
			body.write_string(dangling)
			f.indent--
			indents = f.indents()
			if stmt.is_scoped {
				if stmt.body.len == 0 && dangling == '' && brace_trailing == '' {
					sb.write_string('${indents}{}\n')
				} else {
					sb.write_string('${indents}{${brace_trailing}\n')
					sb.write_string(body.str())
					sb.write_string('${indents}}\n')
				}
			} else {
				sb.write_string(body.str())
			}
		}
		DeclStmt {
			// keep `fn name()` and `name :: fn name()` user style
			if a.expr(stmt.value) is FnExpr && f.is_fn_keyword_at(stmt.pos.index) {
				sb.write_string('${indents}${f.expr(a, stmt.value)}${f.trailing(stmt.pos.line)}\n')
			} else {
				pub_str := if stmt.is_pub { w.c_pub_decl_prefix } else { '' }
				is_const := stmt.hints.has(.const)
				head := if !stmt.type_hint.is_unknown() {
					// `x :<type>: ..` (const) or `x :<type>= ..` (mutable)
					sep := if is_const { ':' } else { '=' }
					'${stmt.ident} :${f.type(a, stmt.type_hint)}${sep}'
				} else {
					assign := if is_const { '::' } else { ':=' }
					'${stmt.ident} ${assign}'
				}
				expr := if foreign := stmt.foreign.get() {
					mut parts := ['\$foreign', foreign.lib]
					if foreign.is_getter {
						parts << 'fn'
					}
					if foreign.is_getter || (foreign.symbol != '' && foreign.symbol != stmt.ident) {
						parts << '\'${foreign.symbol}\''
					}
					parts.join(' ')
				} else {
					f.col = indents.len + head.len + 1
					f.expr(a, strip_redundant_cast(a, stmt.value, stmt.type_hint))
				}
				sb.write_string('${indents}${pub_str}${head} ${expr}${f.trailing(a.stmt_end_line(id,
					stmt.pos.line))}\n')
			}
		}
		AssertStmt {
			f.col = indents.len + 'assert '.len
			expr := f.expr(a, stmt.expr)
			message := if stmt.message == c_nothing {
				''
			} else {
				', ${f.expr(a, stmt.message)}'
			}
			sb.write_string('${indents}assert ${expr}${message}${f.trailing(a.stmt_end_line(id,
				stmt.pos.line))}\n')
		}
		PrintStmt {
			f.col = indents.len + '${stmt.kind}'.len + 1
			expr := f.expr(a, stmt.expr)
			sb.write_string('${indents}${stmt.kind}(${expr})${f.trailing(a.stmt_end_line(id,
				stmt.pos.line))}\n')
		}
		ForStmt {
			header := f.for_header(a, stmt)
			label := if stmt.label != '' { '${stmt.label}: ' } else { '' }
			sb.write_string('${indents}${label}${header} ${f.braced_body(a, stmt.body,
				indents)}\n')
		}
		ExprStmt {
			f.col = indents.len
			sb.write_string('${indents}${f.expr(a, stmt.expr)}${f.trailing(a.stmt_end_line(id,
				stmt.pos.line))}\n')
		}
		ReturnStmt {
			mut expr := ''
			if stmt.expr != c_nothing {
				f.col = indents.len + 'return '.len
				expr = ' ' + f.expr(a, stmt.expr)
			}
			sb.write_string('${indents}return${expr}${f.trailing(a.stmt_end_line(id, stmt.pos.line))}\n')
		}
		BreakStmt {
			label := if stmt.label != '' { ' ${stmt.label}' } else { '' }
			sb.write_string('${indents}break${label}${f.trailing(stmt.pos.line)}\n')
		}
		ContinueStmt {
			label := if stmt.label != '' { ' ${stmt.label}' } else { '' }
			sb.write_string('${indents}continue${label}${f.trailing(stmt.pos.line)}\n')
		}
		UnionOrStructDeclStmt {
			mut fields := strings.new_builder(128)
			f.indent++
			indents = f.indents()
			f.last_emitted_line = f.line_at(stmt.pos.index)
			mut max_ident := 0
			for field in stmt.fields {
				if field.ident.len > max_ident {
					max_ident = field.ident.len
				}
			}
			for i, field in stmt.fields {
				lead := f.leading(field.pos.index, indents)
				fields.write_string(lead)
				// blank lines between fields is kept
				if i > 0 && f.is_source_blank_before(field.pos.index) {
					fields.write_string('\n')
				}
				pad := ' '.repeat(max_ident - field.ident.len + 1)
				default := if field.default != c_nothing {
					' = ${f.expr(a, field.default)}'
				} else {
					''
				}
				fattr := if s := f.attributes_str(a, field.attributes) { ' ${s}' } else { '' }
				fields.write_string('${indents}${field.ident}${pad}${f.type(a, field.type)}${default}${fattr}${f.trailing(field.pos.line)}\n')
				f.last_emitted_line = field.pos.line
			}
			fields.write_string(f.leading(stmt.pos.index + stmt.pos.len - 1, indents))
			f.indent--
			indents = f.indents()
			keyword := if stmt.is_union { w.c_keyword_union_ident } else { w.c_keyword_struct_ident }
			pub_str := if stmt.is_pub { w.c_pub_decl_prefix } else { '' }
			mut attr := ''
			if !stmt.attributes.is_empty() {
				mut parts := []string{}
				for attribute in stmt.attributes {
					if attribute.ident == '' {
						continue
					}
					if attribute.value != c_nothing {
						parts << '${attribute.ident}: ${f.expr(a, attribute.value)}'
					} else {
						parts << attribute.ident
					}
				}
				attr = '${indents}@[${parts.join('; ')}]\n'
			}
			body := fields.str()
			open_close := if body == '' { '{}' } else { '{\n${body}${indents}}' }
			closing_line := f.line_at(stmt.pos.index + stmt.pos.len - 1)
			tps := f.poly_param_decls(a, stmt.poly_params)
			sb.write_string('${attr}${indents}${pub_str}${keyword} ${stmt.ident}${tps} ${open_close}${f.trailing(closing_line)}\n')
		}
		EnumDeclStmt {
			mut fields := strings.new_builder(128)
			f.indent++
			indents = f.indents()
			f.last_emitted_line = f.line_at(stmt.pos.index)
			mut max_enum_ident := 0
			for field in stmt.fields {
				if field.value != c_nothing && field.ident.len > max_enum_ident {
					max_enum_ident = field.ident.len
				}
			}
			for field in stmt.fields {
				fields.write_string(f.leading(field.pos.index, indents))
				if field.value != c_nothing {
					pad := ' '.repeat(max_enum_ident - field.ident.len + 1)
					fields.write_string('${indents}${field.ident}${pad}= ${f.expr(a, field.value)}${f.trailing(field.pos.line)}\n')
				} else {
					fields.write_string('${indents}${field.ident}${f.trailing(field.pos.line)}\n')
				}
				f.last_emitted_line = field.pos.line
			}
			fields.write_string(f.leading(stmt.pos.index + stmt.pos.len - 1, indents))
			f.indent--
			indents = f.indents()
			as_str := if stmt.as_type != .int { ' as ${stmt.as_type}' } else { '' }
			pub_str := if stmt.is_pub { w.c_pub_decl_prefix } else { '' }
			tps := f.poly_param_decls(a, stmt.poly_params)
			attr := if s := f.attributes_str(a, stmt.attributes) { '${indents}${s}\n' } else { '' }
			sb.write_string('${attr}${indents}${pub_str}${w.c_keyword_enum_ident} ${stmt.ident}${tps}${as_str} {\n${fields.str()}${indents}}\n')
		}
		AliasDeclStmt {
			pub_str := if stmt.is_pub { w.c_pub_decl_prefix } else { '' }
			sb.write_string('${indents}${pub_str}${w.c_keyword_alias_ident} ${stmt.ident} = ${f.type(a,
				stmt.target_type)}${f.trailing(stmt.pos.line)}\n')
		}
		ErrorStmt {
			sb.write_string('${indents} // Error: ${stmt.value.text.replace('\n', ' ')}\n')
		}
		SemicolonStmt {
			// NOTE: For now we just omit printing `;`.
			// wfmt should put each statement on its own line, this may or may not change at some point
		}
		CBlockStmt {
			if stmt.is_test {
				sb.write_string('${indents}\$test {\n')
			} else {
				sb.write_string('${indents}\$c ${stmt.lib} {\n')
			}
			for line in stmt.lines {
				sb.write_string('${indents}\t${line}\n')
			}
			sb.write_string('${indents}}\n')
		}
		CompTimeStmt {
			inner := a.stmt(stmt.stmt)
			match stmt.ident {
				.import {
					// formats all of `$import ... (as ...)`
					sb.write_string(f.walk(a, stmt.stmt))
				}
				.if {
					ifx := if inner is ExprStmt { a.expr(inner.expr) } else { Expr(NilExpr{}) }
					body := if ifx is IfExpr {
						f.comptime_if(a, ifx)
					} else {
						f.walk(a, stmt.stmt).trim_space()
					}
					sb.write_string('${indents}${body}\n')
				}
				.load, .code {
					arg := if inner is ExprStmt { f.expr(a, inner.expr) } else { '' }
					sb.write_string('${indents}\$${stmt.ident} ${arg}${f.trailing(stmt.pos.line)}\n')
				}
				.for {
					sb.write_string('${indents}\$${f.walk(a, stmt.stmt).trim_left(' \t')}')
				}
				else {
					// `$println`/`$print`/`$eprintln`/`$eprint`/`$error`
					arg := if inner is ExprStmt { f.expr(a, inner.expr) } else { '' }
					sb.write_string('${indents}\$${stmt.ident}${arg}${f.trailing(stmt.pos.line)}\n')
				}
			}
		}
		ImportStmt {
			src := stmt.source_string()
			// `$import x.y` alias applies to the last segment so `as y` is redundant
			if src.all_after_last('.') == stmt.alias {
				sb.write_string('${indents}\$import ${src}${f.trailing(stmt.pos.line)}\n')
			} else {
				sb.write_string('${indents}\$import ${src} as ${stmt.alias}${f.trailing(stmt.pos.line)}\n')
			}
		}
		ContextPushStmt {
			sb.write_string('${indents}push_context ${f.walk(a, stmt.body).trim_left(' \t')}')
		}
		DeferStmt {
			mode_suffix := if stmt.mode == .function { '(fn)' } else { '' }
			sb.write_string('${indents}defer${mode_suffix} ${f.walk(a, stmt.body).trim_left(' \t')}')
		}
		MarkStmt {
			if stmt.kind != .deleted {
				panic('Undecided behavior at MarkStmt ${stmt.kind}')
			}
		}
	}
	return sb.str()
}

// comptime_if formats `e` as a `$if` / `$else $if` / `$else`.
fn (mut f Fmt) comptime_if(a &AST, e IfExpr) string {
	cond_str := if e.unwrap_ident != '' {
		'${e.unwrap_ident} := ${f.expr(a, e.cond)}'
	} else {
		f.expr(a, e.cond)
	}
	mut sb := strings.new_builder(128)
	defer { unsafe { sb.free() } }
	sb.write_string('\$if ${cond_str} ${f.branch_body(a, e.body, e.is_expr)}')
	for el in e.elseif {
		sb.write_string(' \$else \$if ${f.expr(a, el.cond)} ${f.branch_body(a, el.body,
			e.is_expr)}')
	}
	if e.else != c_nothing {
		sb.write_string(' \$else ${f.branch_body(a, e.else, e.is_expr)}')
	}
	return sb.str()
}

fn (mut f Fmt) infix(a &AST, e InfixExpr) string {
	mut chain := []InfixExpr{}
	defer { unsafe { chain.free() } }
	mut node := e
	for {
		chain << node
		left := a.expr(node.left)
		if left is InfixExpr {
			node = left
		} else {
			break
		}
	}
	mut sb := strings.new_builder(64)
	defer { unsafe { sb.free() } }
	sb.write_string(f.expr(a, node.left))
	for i := chain.len - 1; i >= 0; i-- {
		n := chain[i]
		sb.write_string(' ${n.operator.lexeme} ${f.expr(a, n.right)}')
	}
	return sb.str()
}

struct ChainPart {
	op      string
	operand string
}

fn (mut f Fmt) split_logical(a &AST, e InfixExpr) (string, []ChainPart) {
	prec := e.operator.precedence()
	mut chain := []InfixExpr{}
	mut node := e
	for {
		chain << node
		left := a.expr(node.left)
		if left is InfixExpr && left.operator.precedence() == prec {
			node = left
		} else {
			break
		}
	}
	head := f.expr(a, node.left)
	mut parts := []ChainPart{cap: chain.len}
	for i := chain.len - 1; i >= 0; i-- {
		n := chain[i]
		parts << ChainPart{
			op:      n.operator.lexeme
			operand: f.expr(a, n.right)
		}
	}
	return head, parts
}

fn (mut f Fmt) wrap_cond(a &AST, cond_id ExprId, start_col int) string {
	inline := f.expr(a, cond_id)
	cond := a.expr(cond_id)
	if cond !is InfixExpr {
		return inline
	}
	e := cond as InfixExpr
	// `+ 2` for trailing ` {`
	if e.operator.precedence() != .cond || start_col + inline.len + 2 <= c_max_line_width {
		return inline
	}
	head, parts := f.split_logical(a, e)
	if parts.len == 0 {
		return inline
	}
	cont_indent := c_indent.repeat(f.indent + 1)
	mut sb := strings.new_builder(inline.len + parts.len * cont_indent.len)
	defer { unsafe { sb.free() } }
	sb.write_string(head)
	mut col := start_col + head.len
	for i, p in parts {
		piece_len := 1 + p.op.len + 1 + p.operand.len
		reserve := if i == parts.len - 1 { 2 } else { 0 } // trailing ` {`
		if col + piece_len + reserve > c_max_line_width {
			sb.write_string('\n${cont_indent}${p.op} ${p.operand}')
			col = cont_indent.len + p.op.len + 1 + p.operand.len
		} else {
			sb.write_string(' ${p.op} ${p.operand}')
			col += piece_len
		}
	}
	return sb.str()
}

fn (mut f Fmt) match_case_value(a &AST, match_id ExprId, cond_id ExprId) string {
	cond := a.expr(cond_id)
	if cond is InfixExpr {
		if cond.operator.kind == .or {
			right := a.expr(cond.right)
			if right is InfixExpr && right.operator.kind == .eq && right.left == match_id {
				return '${f.match_case_value(a, match_id, cond.left)}, ${f.expr(a, right.right)}'
			}
		}
		return f.expr(a, cond.right)
	}
	return f.expr(a, cond_id)
}

pub fn (mut f Fmt) expr(a &AST, id ExprId) string {
	if id == c_nothing {
		return ''
	}
	e := a.expr(id)
	return match e {
		NilExpr {
			if e.is_none {
				'none'
			} else {
				'nil'
			}
		}
		BasicLitExpr {
			match e.kind {
				.integer, .float, .bool {
					'${e.value}'
				}
				.string, .cstring {
					prefix := if e.kind == .cstring { 'c' } else { '' }
					if e.is_raw {
						// raw strings can not contain their own delimiter
						delim := if e.value.contains("'") { '"' } else { "'" }
						'r${delim}${e.value}${delim}'
					} else if e.raw != '' {
						// `raw` is source as-is
						delim := if raw_has_single_quote(e.raw) { '"' } else { "'" }
						'${prefix}${delim}${e.raw}${delim}'
					} else {
						delim := if e.value.contains("'") { '"' } else { "'" }
						'${prefix}${delim}${escape_string_value(e.value, delim[0])}${delim}'
					}
				}
				.rune {
					'`${e.value}`'
				}
			}
		}
		StringInterLitExpr {
			mut s := e.delim + f.inter_part(e, 0)
			for i, expr_id in e.expr_ids {
				fmt_spec := e.fmts[i] or { '' }
				colon := if fmt_spec != '' { ':${fmt_spec}' } else { '' }
				s += '$' + '{${f.expr(a, expr_id)}${colon}}' + f.inter_part(e, i + 1)
			}
			s += e.delim
			// postfix `@`
			if e.is_comptime {
				s += '@comptime'
			} else if e.is_temp {
				s += '@temp'
			} else if e.is_error {
				s += '@error'
			} else if e.at_expr != c_nothing {
				s += '@(${f.expr(a, e.at_expr)})'
			}
			s
		}
		UnionOrStructInitExpr {
			mut targs := ''
			if e.poly_args.len > 0 {
				mut tparts := []string{cap: e.poly_args.len}
				for ta in e.poly_args {
					tparts << f.type(a, ta)
				}
				targs = '.<${tparts.join(', ')}>'
			}
			ident := if e.origin_scope_id != '' {
				'${e.origin_scope_id.all_after_last('.')}.${e.type_ident}${targs}'
			} else {
				'${e.type_ident}${targs}'
			}
			if e.type_ident == w.c_deferred_struct_type_ident {
				// trailing struct params syntax `fn(pos, key: val, ...)`
				prev_inline := f.force_inline
				f.force_inline = true
				mut pairs := []string{cap: e.fields.len}
				for kv in e.fields {
					pairs << '${f.expr(a, kv.key)}: ${f.expr(a, kv.value)}'
				}
				f.force_inline = prev_inline
				pairs.join(', ')
			} else if e.fields.len == 0 {
				'${ident}{}'
			} else {
				col := f.col
				mut keys := []string{cap: e.fields.len}
				for kv_pairs in e.fields {
					keys << f.expr(a, kv_pairs.key)
				}

				comment_idx := f.comment_idx
				last_emitted_line := f.last_emitted_line
				prev_inline := f.force_inline
				f.force_inline = true
				mut pairs := []string{cap: e.fields.len}
				for i, kv_pairs in e.fields {
					if keys[i] == w.c_spread_init_key {
						pairs << '...${f.expr(a, kv_pairs.value)}'
						continue
					}
					pairs << '${keys[i]}: ${f.expr(a, kv_pairs.value)}'
				}
				f.force_inline = prev_inline
				inline := '${ident}{${pairs.join(', ')}}'
				if f.init_inline(e.pos.index, inline) {
					inline
				} else {
					f.comment_idx = comment_idx
					f.last_emitted_line = last_emitted_line
					field_indent := c_indent.repeat(f.indent + 1)
					mut max_key := 0
					for key in keys {
						if key == w.c_spread_init_key {
							// `...<expr>` spread entries have no `:` so they do not need aligning
							continue
						}
						if key.len > max_key {
							max_key = key.len
						}
					}
					mut sb := strings.new_builder(64)
					defer { unsafe { sb.free() } }
					sb.write_string('${ident}{\n')
					for i, kv_pairs in e.fields {
						key_pos := a.expr(kv_pairs.key).pos_bug()
						// keep comments between init fields
						if f.comment_idx < f.comments.len
							&& f.comments[f.comment_idx].pos.index < key_pos.index {
							c := f.comments[f.comment_idx]
							gap := if f.is_source_blank_before(c.pos.index) { 2 } else { 1 }
							f.last_emitted_line = c.pos.line - gap
						}
						sb.write_string(f.leading(key_pos.index, field_indent))
						if keys[i] == w.c_spread_init_key {
							f.col = field_indent.len + keys[i].len
							f.indent++
							value := f.expr(a, kv_pairs.value)
							f.indent--
							sb.write_string('${field_indent}...${value}${f.trailing(key_pos.line)}\n')
							continue
						}
						pad := ' '.repeat(max_key - keys[i].len + 1)
						f.col = field_indent.len + keys[i].len + 1 + pad.len
						// nested blocks in e.g. `or { }` should indent relative to fields
						f.indent++
						value := f.expr(a, kv_pairs.value)
						f.indent--
						sb.write_string('${field_indent}${keys[i]}:${pad}${value}${f.trailing(key_pos.line)}\n')
					}
					sb.write_string('${f.indents()}}')
					f.col = col
					sb.str()
				}
			}
		}
		ArrayInitExpr {
			if !e.is_fixed && !e.type.is_unknown() {
				// `[]<elem>{cap: .., len: .., init: .., @allocator: ..}` (no element list)
				mut parts := []string{}
				if e.cap != c_nothing {
					parts << 'cap: ${f.expr(a, e.cap)}'
				}
				if e.len != c_nothing {
					parts << 'len: ${f.expr(a, e.len)}'
				}
				if e.init != c_nothing {
					parts << 'init: ${f.array_entry(a, e.init, e.type)}'
				}
				if e.allocator != c_nothing {
					parts << '${w.c_at_allocator_key}: ${f.expr(a, e.allocator)}'
				}
				'[]${f.type(a, e.type)}{${parts.join(', ')}}'
			} else {
				// short `[e1, e2]` or fixed `[<len>]<elem>{e1, e2}` / `{init: <expr>}`
				mut open := '['
				mut close := ']'
				elem_type, keep_first_cast := array_init_elem_hint(a, e)
				if e.is_fixed {
					open = '[${f.expr(a, e.len)}]${f.type(a, elem_type)}{'
					close = '}'
				}
				if e.is_fixed && e.init != c_nothing {
					'${open}init: ${f.array_entry(a, e.init, elem_type)}${close}'
				} else if e.exprs.len == 0 {
					'${open}${close}'
				} else {
					col := f.col
					prev_inline := f.force_inline
					f.force_inline = true
					first_enum_chain := array_first_enum_chain(a, e)
					mut els := []string{cap: e.exprs.len}
					for i, ex in e.exprs {
						if i == 0 && keep_first_cast {
							els << f.expr(a, ex)
							continue
						}
						if e.is_fixed {
							els << f.array_entry(a, ex, elem_type)
							continue
						}
						if i > 0 {
							if field := enum_tail_shorthand(a, ex, first_enum_chain) {
								els << field
								continue
							}
						}
						els << f.expr(a, strip_redundant_cast(a, ex, elem_type))
					}
					f.force_inline = prev_inline
					inline := '${open}${els.join(', ')}${close}'
					counts := f.array_line_counts(a, e.exprs)
					cols := f.array_pick_cols(counts, els)

					one_row := counts.len <= 1 || cols >= els.len
					close_index := f.literal_close(e.pos.index, e.is_fixed)
					if close_index > 0 && f.has_comment_in(e.pos.index, close_index) {
						f.array_commented(a, e.exprs, els, open, close, e.pos.index, close_index)
					} else if f.force_inline || (one_row && col + inline.len <= c_max_line_width) {
						inline
					} else {
						f.array_grid(els, cols, open, close)
					}
				}
			}
		}
		MapInitExpr {
			if e.kv_exprs.len == 0 {
				map_type := '#[${f.type(a, e.key_type)}]${f.type(a, e.value_type)}'
				if e.allocator != c_nothing {
					'${map_type}{${w.c_at_allocator_key}: ${f.expr(a, e.allocator)}}'
				} else {
					'${map_type}{}'
				}
			} else {
				comment_idx := f.comment_idx
				last_emitted_line := f.last_emitted_line
				prev_inline := f.force_inline
				f.force_inline = true
				key_hint, value_hint := map_init_kv_hint(a, e)
				mut pairs := []string{cap: e.kv_exprs.len}
				for i, kv_pairs in e.kv_exprs {
					if i == 0 {
						// first pair dictates the key/value types
						pairs << '${f.expr(a, kv_pairs.key)}: ${f.expr(a, kv_pairs.value)}'
						continue
					}
					key := f.expr(a, strip_redundant_cast(a, kv_pairs.key, key_hint))
					value := f.expr(a, strip_redundant_cast(a, kv_pairs.value, value_hint))
					pairs << '${key}: ${value}'
				}
				f.force_inline = prev_inline
				inline := '#{' + pairs.join(', ') + '}'
				if f.init_inline(e.pos.index, inline) {
					inline
				} else {
					f.comment_idx = comment_idx
					f.last_emitted_line = last_emitted_line
					field_indent := c_indent.repeat(f.indent + 1)
					mut sb := strings.new_builder(64)
					defer { unsafe { sb.free() } }
					sb.write_string('#{\n')
					for i, pair in pairs {
						key_pos := a.expr(e.kv_exprs[i].key).pos_bug()
						// keep comments between pairs
						if f.comment_idx < f.comments.len
							&& f.comments[f.comment_idx].pos.index < key_pos.index {
							c := f.comments[f.comment_idx]
							gap := if f.is_source_blank_before(c.pos.index) { 2 } else { 1 }
							f.last_emitted_line = c.pos.line - gap
						}
						sb.write_string(f.leading(key_pos.index, field_indent))
						sb.write_string('${field_indent}${pair}${f.trailing(key_pos.line)}\n')
					}
					sb.write_string('${f.indents()}}')
					sb.str()
				}
			}
		}
		IdentExpr {
			'${e.value}'
		}
		InfixExpr {
			f.infix(a, e)
		}
		PrefixExpr {
			'${e.operator.lexeme}${f.expr(a, e.right)}'
		}
		AssignExpr {
			match e.src_op.kind {
				.plus_plus, .dash_dash {
					// postfix `i++` / `i--` as before desugaring to `i = i + 1`
					'${f.expr(a, e.left)}${e.src_op.lexeme}'
				}
				.unknown, .assign {
					'${f.expr(a, e.left)} ${e.operator.lexeme} ${f.expr(a, e.right)}'
				}
				else {
					rhs := a.expr(e.right)
					operand := if rhs is InfixExpr {
						f.expr(a, rhs.right)
					} else {
						f.expr(a, e.right)
					}
					'${f.expr(a, e.left)} ${e.src_op.lexeme} ${operand}'
				}
			}
		}
		CallExpr {
			mut targs := ''
			if e.poly_args.len > 0 {
				mut tparts := []string{cap: e.poly_args.len}
				for ta in e.poly_args {
					tparts << f.type(a, ta)
				}
				targs = '.<${tparts.join(', ')}>'
			}
			// keep named args per line if the source also does
			mut named_multiline := ''
			if !f.force_inline && e.args.len > 0 {
				last := a.expr(e.args.last())
				if last is UnionOrStructInitExpr
					&& last.type_ident == w.c_deferred_struct_type_ident
					&& !f.is_call_args_single_source_line(last.pos.index) {
					named_multiline = f.call_named_args_multiline(a, e, last, targs)
				}
			}
			mut argsb := strings.new_builder(64)
			defer { unsafe { argsb.free() } }
			if named_multiline == '' {
				argsb.write_string('(')
				for i, arg_id in e.args {
					if i > 0 {
						argsb.write_string(', ')
					}
					argsb.write_string(f.expr(a, arg_id))
				}
				argsb.write_string(')')
			}
			args := argsb.str()
			or_str := if e.or_block != c_nothing {
				if inline := f.inline_block(a, e.or_block) {
					' or ${inline}'
				} else {
					' or ${f.walk(a, e.or_block).trim_left(' \t').trim_right('\n')}'
				}
			} else if e.propagate {
				'!'
			} else {
				''
			}
			spawn_str := if e.is_spawn { '${w.Keyword.spawn} ' } else { '' }
			if named_multiline != '' {
				'${spawn_str}${named_multiline}${or_str}'
			} else {
				'${spawn_str}${f.expr(a, e.callee)}${targs}${args}${or_str}'
			}
		}
		IndexExpr {
			or_str := if e.or_block != c_nothing {
				if inline := f.inline_block(a, e.or_block) {
					' or ${inline}'
				} else {
					' or ${f.walk(a, e.or_block).trim_left(' \t').trim_right('\n')}'
				}
			} else {
				''
			}
			'${f.expr(a, e.left)}[${f.expr(a, e.index)}]${or_str}'
		}
		FnExpr {
			mut receiver := ''
			if recv := e.receiver() {
				receiver = ' (${recv.ident} ${f.type(a, recv.type)})'
			}

			ident := if e.ident != '' && !e.is_anonymous {
				if e.ident in w.c_op_method_idents {
					' ${e.ident} '
				} else {
					' ${e.ident}${f.poly_param_decls(a, e.poly_params)}'
				}
			} else {
				''
			}

			mut captures := ''
			if e.captures.len > 0 {
				mut cb := strings.new_builder(32)
				defer { unsafe { cb.free() } }
				cb.write_string(' [')
				for i, c in e.captures {
					if i > 0 {
						cb.write_string(', ')
					}
					cb.write_string(c)
				}
				cb.write_string(']')
				captures = cb.str()
			}

			mut pb := strings.new_builder(64)
			defer { unsafe { pb.free() } }
			pb.write_string('(')
			mut first := true
			for i, p in e.params {
				if e.is_method && i == 0 {
					continue
				}
				if !first {
					pb.write_string(', ')
				}
				first = false
				if p.is_variadic {
					elem := if p.type is types.Array {
						p.type.value_type
					} else if p.type is types.FixedArray {
						p.type.value_type
					} else {
						p.type
					}
					pb.write_string('${p.ident} ...${f.type(a, elem)}')
				} else {
					pb.write_string('${p.ident} ${f.type(a, p.type)}')
				}
			}
			pb.write_string(')')
			params := pb.str()

			type_str := if return_type := e.return_type.get() {
				' ${f.type(a, return_type)}'
			} else {
				''
			}

			mut aparts := []string{}
			for at in e.attributes {
				if at.ident == '' {
					continue
				}
				if at.value != c_nothing {
					aparts << '${at.ident}: ${f.expr(a, at.value)}'
				} else {
					aparts << at.ident
				}
			}
			attr := if aparts.len > 0 { '@[${aparts.join('; ')}]\n${f.indents()}' } else { '' }
			pub_str := if e.is_pub { w.c_pub_decl_prefix } else { '' }

			if foreign := e.foreign.get() {
				sym_str := if foreign.symbol != '' { " '${foreign.symbol}'" } else { '' }
				'${attr}${pub_str}fn${receiver}${captures}${ident}${params}${type_str} \$foreign ${foreign.lib}${sym_str}'
			} else {
				outer_indents := f.indents()
				body_stmt := a.stmt(e.body)
				body_open := if body_stmt is BlockStmt { body_stmt.pos.index } else { e.pos.index }

				if f.has_comment_in(e.pos.index, body_open) {
					sig := f.source[e.pos.index..body_open].bytestr()
					f.consume_comments_until(body_open)
					body := f.walk(a, e.body).trim_right('\n')
					'${attr}${pub_str}${sig}{\n${body}\n${outer_indents}}'
				} else {
					mut modify_str := ''
					if e.modify_body != c_nothing {
						modify_str = '\n${outer_indents}\$modify ${f.walk(a, e.modify_body).trim_left(' \t').trim_right('\n')}'
					}
					body := f.walk(a, e.body).trim_right('\n')
					head := '${attr}${pub_str}fn${receiver}${captures}${ident}${params}${type_str}${modify_str}'
					if body.trim_space() == '' {
						'${head} {}'
					} else {
						'${head} {\n${body}\n${outer_indents}}'
					}
				}
			}
		}
		MemberExpr {
			if e.dyn_ident != c_nothing {
				'${f.expr(a, e.left)}.\$(${f.expr(a, e.dyn_ident)})'
			} else {
				'${f.expr(a, e.left)}.${e.ident}'
			}
		}
		GroupExpr {
			'(${f.expr(a, e.expr)})'
		}
		ErrorExpr {
			'/* Error: ${e.value.text.replace('\n', ' ')} */'
		}
		CompTimeExpr {
			if e.ident == .sizeof && e.poly_args.len == 1 {
				'\$sizeof(${f.type(a, e.poly_args[0])})'
			} else if e.ident == .typeof && e.poly_args.len == 1 {
				'\$typeof(${f.type(a, e.poly_args[0])})'
			} else if e.expr == c_nothing {
				// expression with no operands (e.g. `$returned`)
				'$${e.ident}'
			} else if e.ident == .typeof {
				'\$typeof(${f.expr(a, e.expr)})'
			} else if e.ident == .to {
				mut tparts := []string{cap: e.poly_args.len}
				for ta in e.poly_args {
					tparts << f.type(a, ta)
				}
				'\$to.<${tparts.join(', ')}>(${f.expr(a, e.expr)})'
			} else {
				inner := a.expr(e.expr)
				if inner is IfExpr {
					f.comptime_if(a, inner)
				} else if inner is GroupExpr {
					'$${e.ident}${f.expr(a, e.expr)}'
				} else {
					'$${e.ident} ${f.expr(a, e.expr)}'
				}
			}
		}
		ContextExpr {
			'context'
		}
		EnumValueExpr {
			'.${e.ident}'
		}
		CompTimeConstExpr {
			'@${e.namespace}.${e.ident}'
		}
		CastExpr {
			'${f.type(a, e.type)}(${f.expr(a, e.expr)})'
		}
		IfExpr {
			indents := f.indents()
			mut sb := strings.new_builder(128)
			defer { unsafe { sb.free() } }
			if e.is_match() {
				sb.write_string('match ${f.expr(a, e.match_expr)} {\n')
				f.indent++
				inner_indents := f.indents()
				sb.write_string('${inner_indents}${f.match_case_value(a, e.match_expr,
					e.cond)} ${f.branch_body(a, e.body, true)}\n')
				for el in e.elseif {
					sb.write_string('${inner_indents}${f.match_case_value(a, e.match_expr,
						el.cond)} ${f.branch_body(a, el.body, true)}\n')
				}
				if e.else != c_nothing {
					sb.write_string('${inner_indents}else ${f.branch_body(a, e.else, true)}\n')
				}
				f.indent--
				sb.write_string('${indents}}')
				sb.str()
			} else {
				if_col := f.col
				cond_str := if e.unwrap_ident != '' {
					'${e.unwrap_ident} := ${f.expr(a, e.cond)}'
				} else {
					f.wrap_cond(a, e.cond, if_col + 'if '.len)
				}
				sb.write_string('if ${cond_str} ${f.branch_body(a, e.body, e.is_expr)}')
				for el in e.elseif {
					el_cond := f.wrap_cond(a, el.cond, if_col + '} else if '.len)
					sb.write_string(' else if ${el_cond} ${f.branch_body(a, el.body, e.is_expr)}')
				}
				if e.else != c_nothing {
					sb.write_string(' else ${f.branch_body(a, e.else, e.is_expr)}')
				}
				sb.str()
			}
		}
		MarkExpr {
			if e.kind != .deleted {
				panic('Undecided behavior at MarkExpr ${e.kind}')
			}
			''
		}
		ChanExpr {
			f.chan_expr(a, e)
		}
	}
}

// chan_expr formats `chan T{cap: <n>}`, `<-ch`, `ch <- x` and `select { ... }`.
fn (mut f Fmt) chan_expr(a &AST, e ChanExpr) string {
	or_str := if e.or_block != c_nothing {
		if inline := f.inline_block(a, e.or_block) {
			' or ${inline}'
		} else {
			' or ${f.walk(a, e.or_block).trim_left(' \t').trim_right('\n')}'
		}
	} else if e.propagate {
		'!'
	} else {
		''
	}
	return match e.kind {
		.init {
			cap := if e.cap != c_nothing { '${w.c_chan_cap_field}: ${f.expr(a, e.cap)}' } else { '' }
			'${w.Keyword.chan} ${f.type(a, e.elem_type)}{${cap}}'
		}
		.pop {
			'<-${f.expr(a, e.right)}${or_str}'
		}
		.push {
			'${f.expr(a, e.left)} <- ${f.expr(a, e.right)}${or_str}'
		}
		.select {
			indents := f.indents()
			mut sb := strings.new_builder(128)
			defer { unsafe { sb.free() } }
			sb.write_string('${w.Keyword.select} {\n')
			f.indent++
			inner_indents := f.indents()
			for branch in e.branches {
				head := match branch.kind {
					.pop_decl { '${branch.ident} := ${f.expr(a, branch.expr)}' }
					.pop_assign { '${f.expr(a, branch.left)} = ${f.expr(a, branch.expr)}' }
					.push, .timeout { f.expr(a, branch.expr) }
					.else { 'else' }
				}
				sb.write_string('${inner_indents}${head} ${f.branch_body(a, branch.body,
					false)}\n')
			}
			f.indent--
			sb.write_string('${indents}}')
			sb.str()
		}
	}
}

// attributes_str formats `@[a; b: <expr>]` (attributes), returns `none` if attributes are empty.
pub fn (mut f Fmt) attributes_str(a &AST, attrs [4]Attribute) ?string {
	if attrs.is_empty() {
		return none
	}
	mut parts := []string{}
	for attribute in attrs {
		if attribute.ident == '' {
			continue
		}
		if attribute.value != c_nothing {
			parts << '${attribute.ident}: ${f.expr(a, attribute.value)}'
		} else {
			parts << attribute.ident
		}
	}
	return '@[${parts.join('; ')}]'
}

// poly_param_decls formats `.<$N int, $T>` polymorphic parameters.
pub fn (mut f Fmt) poly_param_decls(a &AST, tps []PolyParamDecl) string {
	if tps.len == 0 {
		return ''
	}
	mut parts := []string{cap: tps.len}
	for tp in tps {
		if tp.is_value {
			parts << '\$${tp.ident} ${f.type(a, tp.value_type)}'
		} else {
			parts << '\$${tp.ident}'
		}
	}
	return '.<${parts.join(', ')}>'
}

pub fn (mut f Fmt) type(a &AST, type types.Type) string {
	refs := '&'.repeat(type.refs())
	return match type {
		types.Primitive {
			if type.type == .void && refs != '' {
				refs + 'void'
			} else {
				refs + f.w_type(type.type)
			}
		}
		types.Void {
			if refs != '' {
				refs + 'void'
			} else {
				''
			}
		}
		types.Struct, types.Union, types.Enum, types.Alias {
			refs + type.ident
		}
		types.Deferred {
			// `thread` / `thread T` / `chan T`
			if type.scope_id == w.c_sync_scope_id && type.ident == w.c_sync_chan_ident
				&& type.poly_args.len == 1 {
				return refs + '${w.Keyword.chan} ' + f.type(a, type.poly_args[0])
			}
			if type.scope_id == w.c_async_scope_id {
				if type.ident == w.c_async_void_thread_ident {
					return refs + w.c_thread_type_ident
				}
				if type.ident == w.c_async_thread_ident && type.poly_args.len == 1 {
					return refs + w.c_thread_type_ident + ' ' + f.type(a, type.poly_args[0])
				}
			}
			mut targs := ''
			if type.poly_args.len > 0 {
				mut tparts := []string{cap: type.poly_args.len}
				for ta in type.poly_args {
					tparts << f.type(a, ta)
				}
				targs = '.<${tparts.join(', ')}>'
			}
			refs + type.ident + targs
		}
		types.TRef {
			refs + type.ident
		}
		types.FixedArray {
			size := if type.len_expr != c_nothing {
				f.expr(a, type.len_expr)
			} else {
				type.len.str()
			}
			refs + '[${size}]' + f.type(a, type.value_type)
		}
		types.Array {
			// NOTE: not `type.ident()`
			refs + '[]' + f.type(a, type.value_type)
		}
		types.Map {
			refs + '#[' + f.type(a, type.key_type) + ']' + f.type(a, type.value_type)
		}
		types.FnType {
			mut parts := []string{cap: type.params.len}
			for param in type.params {
				pt := f.type(a, param.type)
				parts << if param.ident != '' { '${param.ident} ${pt}' } else { pt }
			}
			mut rt := ''
			if return_type := type.return_type.get() {
				rt = f.type(a, return_type)
			}
			refs + 'fn (${parts.join(', ')}) ${rt}'.trim_space()
		}
		types.String, types.Rune, types.Nil, types.Err, types.FFILib {
			refs + type.ident()
		}
		types.OptionType {
			'?' + f.type(a, type.value_type)
		}
		types.ResultType {
			'!' + f.type(a, type.value_type)
		}
		types.PolyParam {
			refs + '\$' + type.ident
		}
		types.PolyValue {
			'${type.value}'
		}
	}
}

pub fn (mut f Fmt) w_type(type w.Type) string {
	return match type {
		.void {
			''
		}
		else {
			'${type}'
		}
	}
}
