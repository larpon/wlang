// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import encoding.utf8
$import mem
$import strings
$import w
$import w.types

// `// w:fmt off` disables formatting; `// w:fmt on` re-enables it.
pub c_wfmt_off :: 'w:fmt off'
pub c_wfmt_on :: 'w:fmt on'

pub c_indent :: '\t'

pub c_max_line_width :: 120

pub struct Comment {
	pos      w.Pos
	text     string // raw lexeme including `//` / `/* */`
	is_block bool // `true` for `/* ... */`, `false` for `// ...`
}

struct WfmtSpan {
	start int
	end   int
}

pub struct Fmt {
	indent            int
	comments          []Comment // collected from `Ast.comments`
	comment_idx       int // cursor into `comments`
	source            []u8 // raw source buffer
	newlines          []int // byte index of every `\n` in `source`
	wfmt_spans        []WfmtSpan
	wfmt_until_index  int // byte index
	last_emitted_line int // source line num
	last_was_alias    bool
	last_was_block    bool
	col               int // chars already on the current line before the expr being formatted
	force_inline      bool
	types_reg         &types.Types = nil
	allocator         mem.Allocator
}

// raw_has_single_quote returns `true` if `raw` contains an unescaped `'`.
fn raw_has_single_quote(raw string) bool {
	for i := 0; i < int(raw.len); i++ {
		if raw.str[i] == `\\` {
			i++
			continue
		}
		if raw.str[i] == `'` {
			return true
		}
	}
	return false
}

// inter_part returns literal part `i` of `e` (prioritizing `raw` if available).
fn (f &Fmt) inter_part(sd &StringInterData, i int) string {
	if i < sd.raws.len {
		return sd.raws[i]
	}
	d := if int(sd.delim.len) > 0 { sd.delim.str[0] } else { u8(`'`) }
	value := if i < sd.strs.len { sd.strs[i] } else { '' }
	return f.escape_string_value(value, d)
}

fn (f &Fmt) escape_string_value(value string, delim u8) string {
	sb := strings.new_builder(int(value.len) + 8, f.allocator)
	for i := 0; i < int(value.len); i++ {
		c := value.str[i]
		if c >= u8(0x80) {
			seq_len := c.utf8_char_len()
			if seq_len > 1 && i + seq_len <= int(value.len) && utf8.validate(value.str + i, seq_len) {
				sb.write_ptr(value.str + i, seq_len)
				i += seq_len - 1
			} else {
				sb.write_string('\\x')
				sb.write_string(c.hex(f.allocator))
			}
			continue
		}
		if c == u8(92) {
			sb.write_string('\\\\') // `\`
		} else if c == u8(10) {
			sb.write_string('\\n')
		} else if c == u8(9) {
			sb.write_string('\\t')
		} else if c == u8(13) {
			sb.write_string('\\r')
		} else if c == u8(11) {
			sb.write_string('\\v')
		} else if c == u8(12) {
			sb.write_string('\\f')
		} else if c == u8(0) {
			sb.write_string('\\0')
		} else if c < u8(32) || c == u8(127) {
			// invisible / control byte (e.g. ESC 0x1b) -> `\xHH`
			sb.write_string('\\x')
			sb.write_string(c.hex(f.allocator))
		} else {
			if c == delim {
				sb.write_u8(92)
			}
			sb.write_u8(c)
		}
	}
	return sb.clone(f.allocator)
}

// comment_text returns the printable text of `c`.
fn (f &Fmt) comment_text(c Comment) string {
	if c.is_block {
		return c.text
	}
	text := c.text.trim_right(' \t', f.allocator)
	// `//comment` -> `// comment`, `////` separators and `//\t` stay as is
	if text.len > 2 && text[2] != ` ` && text[2] != `\t` && text[2] != `/` {
		return '// ${text.substr(2, int(text.len), f.allocator)}'@(f.allocator)
	}
	return text
}

// leading_comments writes any "pending" comments positioned before source `index`, one per line at `indents`.
fn (f &Fmt) leading_comments(index int, indents string) string {
	al := f.allocator
	sb := strings.new_builder(64, al)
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
		sb.write_string('${indents}${f.comment_text(c)}\n'@(al))
		f.last_emitted_line = f.line_at(c.pos.index + int(c.text.len))
		f.comment_idx++
	}
	return sb.clone(al)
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

// source_str returns `source[start..end]` as a string.
fn (f &Fmt) source_str(start int, end int) string {
	if end <= start {
		return ''
	}
	return f.source.slice_view(start, end).bytestr(f.allocator)
}

// as_is returns the raw source in the span discribed by `span`.
fn (f &Fmt) as_is(span WfmtSpan) string {
	return '${f.source_str(span.start, span.end).trim_right('\n', f.allocator)}\n'@(f.allocator)
}

fn (f &Fmt) build_wfmt_spans() {
	off := -1
	for c in f.comments {
		if c.is_block {
			continue
		}
		directive :: c.text.trim_string_left('//', f.allocator).trim_space(f.allocator)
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
	i := if index > f.source.len { f.source.len } else { index }
	for i > 0 && f.source[i - 1] != `\n` {
		i--
	}
	return i
}

// line_end returns the byte index of the newline ending the line containing `index` (or source end).
fn (f &Fmt) line_end(index int) int {
	i := index
	for i < f.source.len && f.source[i] != `\n` {
		i++
	}
	return i
}

fn (f &Fmt) build_newline_cache() {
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
	lo := 0
	hi := f.newlines.len
	for lo < hi {
		mid :: (lo + hi) / 2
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
	after := if index + 2 < f.source.len { f.source[index + 2] } else { u8(` `) }
	return !is_ident_continue(after)
}

// is_source_blank_before returns `true` when the source has a blank line directly above the statement at `index`
fn (f &Fmt) is_source_blank_before(index int) bool {
	if index <= 0 || index > f.source.len {
		return false
	}
	ls := f.line_start(index)
	// inline with its block opener (e.g. `{ return a }`): no blank-line concept applies.
	if f.source_str(ls, index).trim_space(f.allocator) != '' {
		return false
	}
	blanks := 0
	for ls > 0 {
		prev_end := ls - 1 // the `\n` ending the previous line
		prev_start := f.line_start(prev_end)
		line := f.source_str(prev_start, prev_end).trim_space(f.allocator)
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
fn (f &Fmt) stmt_start_index(a &Ast, id StmtId) int {
	stmt := a.stmt(id)
	has_attributes := false
	if stmt.kind == .struct_decl {
		has_attributes = !a.struct_decl_data(stmt).attributes.is_empty()
	} else if stmt.kind == .alias_decl {
		has_attributes = !stmt.data.alias_decl.attributes.is_empty()
	} else if stmt.kind == .decl {
		value := a.expr(stmt.data.decl.value)
		if value.kind == .fn_expr {
			has_attributes = !a.fn_data(value).attributes.is_empty()
		}
	}
	if has_attributes {
		ls := f.line_start(stmt.pos.index)
		for ls > 0 {
			prev_start := f.line_start(ls - 1)
			if f.source_str(prev_start, ls - 1).trim_space(f.allocator).starts_with('@[') {
				ls = prev_start
			} else {
				break
			}
		}
		return ls
	}
	is_pub :: match stmt.kind {
		.decl { stmt.data.decl.is_pub }
		.struct_decl { a.struct_decl_data(stmt).is_pub }
		.enum_decl { a.enum_decl_data(stmt).is_pub }
		.alias_decl { stmt.data.alias_decl.is_pub }
		else { false }
	}
	if is_pub {
		return f.line_start(stmt.pos.index)
	}
	return stmt.pos.index
}

fn (f &Fmt) stmt_end_line(a &Ast, id StmtId) int {
	stmt :: a.stmt(id)
	end := stmt.pos.index + stmt.pos.len
	if stmt.kind == .decl {
		value := a.expr(stmt.data.decl.value)
		if value.kind == .fn_expr && a.fn_data(value).foreign_lib == '' {
			end = f.block_end(a, a.fn_data(value).body, end)
		}
	} else if stmt.kind == .for_stmt {
		end = f.block_end(a, stmt.data.for.stmt_body, end)
	} else if stmt.kind == .expr_stmt {
		expr :: a.expr(stmt.data.es.expr)
		if expr.kind == .if_expr {
			block := expr.data.if.body
			if expr.data.if.else_id != c_nothing {
				block = expr.data.if.else_id
			} else if expr.data.if.elseif.len > 0 {
				block = expr.data.if.elseif[expr.data.if.elseif.len - 1].body
			}
			end = f.block_end(a, block, end)
		}
	}
	return f.line_at(end)
}

fn (f &Fmt) block_end(a &Ast, block StmtId, fallback int) int {
	body :: a.stmt(block)
	if body.kind == .block {
		return body.pos.index + body.pos.len
	}
	return fallback
}

fn (f &Fmt) is_init_single_source_line(start int) bool {
	if start < 0 || start >= f.source.len {
		return false
	}
	i := start
	for i < f.source.len && f.source[i] != `{` {
		if f.source[i] == `\n` {
			return false
		}
		i++
	}
	depth := 0
	for i < f.source.len {
		ch :: f.source[i]
		if ch == `{` {
			depth++
		} else if ch == `}` {
			depth--
			if depth == 0 {
				return true
			}
		} else if ch == `\n` {
			return false
		}
		i++
	}
	return false
}

fn (f &Fmt) init_inline(start int, inline string) bool {
	if f.force_inline {
		return true
	}
	return f.is_init_single_source_line(start) && f.col + int(inline.len) <= c_max_line_width
}

fn (f &Fmt) is_call_args_single_source_line(start int) bool {
	if start < 0 || start >= f.source.len {
		return false
	}
	depth := 0
	for i := start; i < f.source.len; i++ {
		ch :: f.source[i]
		if ch == `\n` {
			return false
		} else if ch == `(` {
			depth++
		} else if ch == `)` {
			if depth == 0 {
				return true
			}
			depth--
		}
	}
	return false
}

fn (f &Fmt) call_named_args_multiline(a &Ast, e Expr, kv Expr, targs string) string {
	al := f.allocator
	col :: f.col
	field_indent := c_indent.repeat(f.indent + 1, al)
	keys := []string{cap: kv.data.struct_ini.kvs.len, @allocator: al}
	for kv_pairs in kv.data.struct_ini.kvs {
		keys << f.expr(a, kv_pairs.key)
	}
	max_key := 0
	for key in keys {
		if int(key.len) > max_key {
			max_key = int(key.len)
		}
	}
	sb := strings.new_builder(64, al)
	sb.write_string('${f.expr(a, e.data.call.left)}${targs}('@(al))
	prev_inline :: f.force_inline
	f.force_inline = true
	for i := 0; i < e.data.call.exprs.len - 1; i++ {
		if i > 0 {
			sb.write_string(', ')
		}
		sb.write_string(f.expr(a, e.data.call.exprs[i]))
	}
	f.force_inline = prev_inline
	if e.data.call.exprs.len > 1 {
		sb.write_string(',')
	}
	sb.write_string('\n')
	for i, kv_pairs in kv.data.struct_ini.kvs {
		key_pos :: a.expr(kv_pairs.key).pos
		// keep comments between named arguments
		sb.write_string(f.leading_comments(key_pos.index, field_indent))
		pad :: ' '.repeat(max_key - int(keys[i].len) + 1, al)
		f.col = int(field_indent.len) + int(keys[i].len) + 1 + int(pad.len)
		// nested blocks indent relative to the named arguments
		f.indent++
		value :: f.expr(a, kv_pairs.value)
		f.indent--
		sb.write_string('${field_indent}${keys[i]}:${pad}${value}${f.trailing_comments(key_pos.line)}\n'@(al))
	}
	sb.write_string('${f.indents()})'@(al))
	f.col = col
	return sb.clone(al)
}

fn (f &Fmt) inline_block(a &Ast, block StmtId) ?string {
	al := f.allocator
	body := a.stmt(block)
	if body.kind == .block && body.data.block.body.len == 1 && f.is_init_single_source_line(body.pos.index)
		&& !f.has_comment_in(body.pos.index, body.pos.index + body.pos.len) {
		inner :: a.stmt(body.data.block.body[0])
		if inner.kind == .expr_stmt {
			return '{ ${f.expr(a, inner.data.es.expr)} }'@(al)
		}
		if inner.kind == .return_stmt {
			if inner.data.es.expr == c_nothing {
				return '{ return }'
			}
			return '{ return ${f.expr(a, inner.data.es.expr)} }'@(al)
		}
		if inner.kind == .break_stmt {
			if inner.data.scoperef.label != '' {
				return '{ break ${inner.data.scoperef.label} }'@(al)
			}
			return '{ break }'
		}
		if inner.kind == .continue_stmt {
			if inner.data.scoperef.label != '' {
				return '{ continue ${inner.data.scoperef.label} }'@(al)
			}
			return '{ continue }'
		}
	}
	return none
}

fn (f &Fmt) branch_body(a &Ast, block StmtId, allow_inline bool) string {
	if allow_inline {
		if inline := f.inline_block(a, block) {
			return inline
		}
	}
	return f.walk(a, block).trim_left(' \t', f.allocator).trim_right('\n', f.allocator)
}

fn (f &Fmt) match_branch_body(a &Ast, block StmtId, close_line int) string {
	body :: f.branch_body(a, block, true)
	pos :: a.stmt(block).pos
	end_line :: f.line_at(pos.index + pos.len - 1)
	f.last_emitted_line = end_line
	if end_line == close_line {
		return body
	}
	return '${body}${f.trailing_comments(end_line)}'@(f.allocator)
}

// gcd returns the Greatest Common Divisor of `a` and `b` (`gcd(0, n) == n`).
fn gcd(a int, b int) int {
	return if b == 0 { a } else { gcd(b, a % b) }
}

fn (f &Fmt) array_entry(a &Ast, id ExprId, elem_type types.TypeId) string {
	if field := enum_value_shorthand(a, f.types_reg, id, elem_type, f.allocator) {
		return field
	}
	return f.expr(a, strip_redundant_cast(a, f.types_reg, id, elem_type))
}

// array_line_counts returns the number of `exprs` on each distinct source line.
fn (f &Fmt) array_line_counts(a &Ast, exprs []ExprId) []int {
	counts := []int{@allocator: f.allocator}
	cur_line := -1
	for ex in exprs {
		line :: f.line_at(a.expr(ex).pos.index)
		if line != cur_line {
			counts << 0
			cur_line = line
		}
		counts[counts.len - 1] = counts[counts.len - 1] + 1
	}
	return counts
}

// all_numeric returns `true` if every element of `els` is a number literal.
fn all_numeric(els []string) bool {
	for s in els {
		if s == '' {
			return false
		}
		for i := 0; i < int(s.len); i++ {
			c := s.str[i]
			if !c.is_hex_digit() && c != `x` && c != `X` && c != `o` && c != `b` && c != `_` && c != `.` && c != `-`
				&& c != `+` {
				return false
			}
		}
	}
	return true
}

// array_fit returns how many of the widest element in `els` fit on one grid row at 120 cols.
fn (f &Fmt) array_fit(els []string) int {
	max_w := 1
	for s in els {
		if int(s.len) > max_w {
			max_w = int(s.len)
		}
	}
	avail :: c_max_line_width - (f.indent + 1) // grid rows are one level deeper
	fit :: avail / (max_w + 2) // `, ` between elements
	return if fit < 1 { 1 } else { fit }
}

// array_pick_cols picks the grid column count.
fn (f &Fmt) array_pick_cols(counts []int, els []string) int {
	if counts.len > 1 {
		g := 0
		for c in counts {
			g = gcd(g, c)
		}
		if g > 1 || !all_numeric(els) {
			return if g < 1 { 1 } else { g }
		}
	}
	fit :: f.array_fit(els)
	cols := 1
	for d := 1; d <= fit && d <= els.len; d++ {
		if els.len % d == 0 {
			cols = d
		}
	}
	return cols
}

// array_grid layout `els` as `cols` (wide) rows.
fn (f &Fmt) array_grid(els []string, cols int, open string, close string) string {
	al := f.allocator
	elem_indent := c_indent.repeat(f.indent + 1, al)
	sb := strings.new_builder(128, al)
	sb.write_string('${open}\n'@(al))
	for i, s in els {
		if i % cols == 0 {
			sb.write_string(elem_indent)
		}
		sb.write_string('${s},'@(al))
		if (i + 1) % cols == 0 || i == els.len - 1 {
			sb.write_string('\n')
		} else {
			sb.write_string(' ')
		}
	}
	sb.write_string('${c_indent.repeat(f.indent, al)}${close}'@(al))
	return sb.clone(al)
}

fn (f &Fmt) array_commented(a &Ast, exprs []ExprId, els []string, open string, close string, open_index int, close_index int) string {
	al := f.allocator
	elem_indent := c_indent.repeat(f.indent + 1, al)
	f.last_emitted_line = f.line_at(open_index)
	sb := strings.new_builder(128, al)
	sb.write_string('${open}\n'@(al))
	for i, s in els {
		index := a.expr(exprs[i]).pos.index
		line := f.line_at(index)
		if i == 0 || f.line_at(a.expr(exprs[i - 1]).pos.index) != line {
			sb.write_string(f.leading_comments(index, elem_indent))
			sb.write_string(elem_indent)
		}
		sb.write_string('${s},'@(al))
		if i == els.len - 1 || f.line_at(a.expr(exprs[i + 1]).pos.index) != line {
			sb.write_string('${f.trailing_comments(line)}\n'@(al))
			f.last_emitted_line = line
		} else {
			sb.write_string(' ')
		}
	}
	sb.write_string(f.leading_comments(close_index, elem_indent))
	sb.write_string('${c_indent.repeat(f.indent, al)}${close}'@(al))
	return sb.clone(al)
}

// literal_close returns the source index of the bracket closing the array literal starting at
// `start` (the `]` of `[...]`, the `}` of a fixed `[N]T{...}`), or `-1`.
fn (f &Fmt) literal_close(start int, is_fixed bool) int {
	i := start
	if is_fixed {
		// the `{` after the `[N]T` type
		depth := 0
		for i < f.source.len {
			c :: f.source[i]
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
	depth := 0
	i := open
	for i < src.len {
		c :: src[i]
		if c == `(` || c == `[` || c == `{` {
			depth++
		} else if c == `)` || c == `]` || c == `}` {
			depth--
			if depth == 0 {
				return i
			}
		} else if c == `'` || c == `"` || c == u8(96) {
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
	i := start + 1
	for i < src.len {
		c :: src[i]
		if c == `\\` {
			i += 2
			continue
		}
		if c == quote {
			return i + 1
		}
		if c == `$` && quote != u8(96) && i + 1 < src.len && src[i + 1] == `{` {
			end :: f.group_close(i + 1)
			if end < 0 {
				return int(src.len)
			}
			i = end + 1
			continue
		}
		i++
	}
	return i
}

// for_header returns the `for ...` part (without the body block) for a `ForStmt`.
fn (f &Fmt) for_header(a &Ast, stmt Stmt) string {
	al := f.allocator
	fd :: stmt.data.for
	match fd.style {
		.for_in_range {
			return 'for ${fd.ident} in ${f.expr(a, fd.cond)}..${f.expr(a, fd.incr)}'@(al)
		}
		.for_in_array {
			idents :: if fd.key_ident != '' {
				'${fd.key_ident}, ${fd.ident}'@(al)
			} else {
				fd.ident
			}
			return 'for ${idents} in ${f.expr(a, fd.cond)}'@(al)
		}
		.while {
			cond := a.expr(fd.cond)
			// the infinite loop `for {}` stores a synthetic `true` condition.
			if cond.kind == .basic_lit && cond.data.lit.value == 'true' {
				return 'for'
			}
			return 'for ${f.expr(a, fd.cond)}'@(al)
		}
		.for {
			init :: if fd.init != c_nothing { f.walk(a, fd.init).trim('\n\t ', al) } else { '' }
			cond :: if fd.cond != c_nothing { f.expr(a, fd.cond) } else { '' }
			if fd.incr == c_nothing {
				return 'for ${init}; ${cond};'@(al)
			}
			return 'for ${init}; ${cond}; ${f.for_incr(a, fd.incr)}'@(al)
		}
	}
}

// for_incr returns the loop increment, (un)sugaring `i = i + 1` / `i = i - 1` to `i++` / `i--`.
fn (f &Fmt) for_incr(a &Ast, incr ExprId) string {
	return f.expr(a, incr)
}

// braced_body returns a `for` loop body (`BlockStmt` without scope) wrapped in `{ ... }`.
fn (f &Fmt) braced_body(a &Ast, body StmtId, indents string) string {
	inner := f.walk(a, body)
	if inner.trim_space(f.allocator) == '' {
		return '{}'
	}
	return '{\n${inner}${indents}}'@(f.allocator)
}

@[inline]
fn is_ident_continue(c u8) bool {
	return c == `_` || (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`)
}

fn (f &Fmt) consume_comments_until(index int) {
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
	end :: f.line_end(start)
	i := start
	comment_seen := false
	for i < end {
		c :: f.source[i]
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

fn (f &Fmt) line_as_is(start int, indents string) string {
	end := f.line_end(start)
	f.consume_comments_until(end)
	return '${indents}${f.source_str(start, end)}\n'@(f.allocator)
}

// trailing_comments returns any trailing comment(s) (` // ...` / ` /* ... */`) for source `line`.
fn (f &Fmt) trailing_comments(line int) string {
	al := f.allocator
	sb := strings.new_builder(32, al)
	for f.comment_idx < f.comments.len && f.comments[f.comment_idx].pos.line == line {
		sb.write_string(' ${f.comment_text(f.comments[f.comment_idx])}'@(al))
		f.comment_idx++
	}
	return sb.clone(al)
}

// is_wfmt_off returns `true` if *first* line of `source` is `// w:fmt off` and no other `// w:fmt on` line(s) follows.
// This is the current official way to mark a whole W source file as being ignored by `wlang fmt ...`.
pub fn is_wfmt_off(source []u8) bool {
	start := 0
	is_first := true
	for start <= source.len {
		end := start
		for end < source.len && source[end] != `\n` {
			end++
		}
		line := source.slice_view(start, end)
		if is_first {
			if !is_wfmt_mark_line(line, c_wfmt_off) {
				return false
			}
			is_first = false
		} else if is_wfmt_mark_line(line, c_wfmt_on) {
			return false
		}
		start = end + 1
	}
	return !is_first
}

fn is_wfmt_mark_line(line []u8, mark string) bool {
	i := 0
	for i < line.len && (line[i] == ` ` || line[i] == `\t`) {
		i++
	}
	if i + 1 >= line.len || line[i] != `/` || line[i + 1] != `/` {
		return false
	}
	i += 2
	for i < line.len && (line[i] == ` ` || line[i] == `\t`) {
		i++
	}
	end := line.len
	for end > i && (line[end - 1] == ` ` || line[end - 1] == `\t` || line[end - 1] == `\r`) {
		end--
	}
	if end - i != int(mark.len) {
		return false
	}
	for j := 0; j < end - i; j++ {
		if line[i + j] != mark.at(j) {
			return false
		}
	}
	return true
}

// format formats `code_ast`. `source` is the source code / buffer the AST was parsed from.
pub fn format(code_ast &Ast, ts &types.Types, source []u8, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	arena := mem.make_arena(grow: true, allocator: alloc)
	defer {
		arena.free()
	}
	f := make_fmt(ts, &arena)
	return f.format(code_ast, source).clone(alloc)
}

// format_expr formats expression `id` of `code_ast`, without comments. `source` is the source code the AST was parsed from.
pub fn format_expr(code_ast &Ast, ts &types.Types, source []u8, id ExprId, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	arena := mem.make_arena(grow: true, allocator: alloc)
	defer {
		arena.free()
	}
	f := make_fmt(ts, &arena)
	f.source = source
	f.build_newline_cache()
	return f.expr(code_ast, id).clone(alloc)
}

// format_stmt formats statement `id` of `code_ast`, without comments. `source` is the source code the AST was parsed from.
pub fn format_stmt(code_ast &Ast, ts &types.Types, source []u8, id StmtId, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	arena := mem.make_arena(grow: true, allocator: alloc)
	defer {
		arena.free()
	}
	f := make_fmt(ts, &arena)
	f.source = source
	f.build_newline_cache()
	return f.walk(code_ast, id).trim_right('\n', alloc)
}

// format_type returns type `tid` formatted as W code.
pub fn format_type(code_ast &Ast, ts &types.Types, tid types.TypeId, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	arena := mem.make_arena(grow: true, allocator: alloc)
	defer {
		arena.free()
	}
	f := make_fmt(ts, &arena)
	return f.type(code_ast, tid).clone(alloc)
}

// make_fmt returns a `Fmt` that allocates its partial results in `arena`.
fn make_fmt(ts &types.Types, arena &mem.Arena) Fmt {
	al :: arena.allocator()
	return Fmt{
		comments:   []Comment{@allocator: al}
		wfmt_spans: []WfmtSpan{@allocator: al}
		newlines:   []int{@allocator: al}
		types_reg:  ts
		allocator:  al
	}
}

pub fn (f &Fmt) format(code_ast &Ast, source []u8) string {
	al := f.allocator
	f.comments = code_ast.comments
	f.comment_idx = 0
	f.source = source
	f.build_newline_cache()
	f.build_wfmt_spans()
	sb := strings.new_builder(source.len + 64, al)
	for id in code_ast.body {
		sb.write_string(f.walk_seq(code_ast, id))
	}
	// dangling comments after last statement (e.g. trailing comments at EOF)
	sb.write_string(f.leading_comments(f.source.len + 1, ''))
	return sb.clone(al).trim_right('\n', al)
}

pub fn (f &Fmt) indents() string {
	return c_indent.repeat(f.indent, f.allocator)
}

fn (f &Fmt) walk_seq(a &Ast, id StmtId) string {
	al := f.allocator
	stmt := a.stmt(id)
	indents := f.indents()
	sb := strings.new_builder(128, al)
	is_top_level :: f.indent == 0
	is_block :: is_top_level && is_block_decl(a, stmt)
	// separate top-level block declarations by a blank line
	needs_blank :: is_top_level && (is_block || f.last_was_block) && f.last_emitted_line > 0
	lead := f.leading_comments(stmt.pos.index, indents)
	if needs_blank && lead != '' && !lead.starts_with('\n') {
		sb.write_string('\n')
	}
	sb.write_string(lead)
	if stmt.pos.index < f.wfmt_until_index {
		return sb.clone(al)
	}
	gap_blank :: f.is_source_blank_before(f.stmt_start_index(a, id))
	prev_was_alias :: f.last_was_alias
	f.last_was_alias = stmt.kind == .alias_decl
	if gap_blank {
		sb.write_string('\n')
	} else if lead == '' && f.last_emitted_line > 0 && (needs_blank || (prev_was_alias && stmt.kind != .alias_decl)) {
		sb.write_string('\n')
	}
	sb.write_string(f.walk(a, id))
	f.last_emitted_line = f.stmt_end_line(a, id)
	if is_top_level {
		f.last_was_block = is_block
	}
	return sb.clone(al)
}

// is_block_decl returns `true` for "block" declarations (struct, union, enum or fn with a body).
fn is_block_decl(a &Ast, stmt Stmt) bool {
	if stmt.kind == .struct_decl || stmt.kind == .enum_decl {
		return true
	}
	if stmt.kind != .decl {
		return false
	}
	value := a.expr(stmt.data.decl.value)
	return value.kind == .fn_expr && a.fn_data(value).foreign_lib == ''
}

// print_kind_name returns the builtin a `PrintStmt` calls.
fn print_kind_name(k PrintKind) string {
	return match k {
		.println { 'println' }
		.print { 'print' }
		.eprintln { 'eprintln' }
		.eprint { 'eprint' }
	}
}

pub fn (f &Fmt) walk(a &Ast, id StmtId) string {
	al := f.allocator
	stmt := a.stmt(id)
	indents := f.indents()

	is_simple :: match stmt.kind {
		.expr_stmt, .assert_stmt, .print_stmt, .return_stmt, .break_stmt, .continue_stmt { true }
		.decl { a.expr(stmt.data.decl.value).kind != .fn_expr }
		else { false }
	}
	if is_simple && f.line_has_interior_comment(stmt.pos.index) {
		return f.line_as_is(stmt.pos.index, indents)
	}

	sb := strings.new_builder(128, al)
	match stmt.kind {
		.block {
			f.indent++
			f.last_emitted_line = f.line_at(stmt.pos.index)
			brace_trailing := if stmt.data.block.is_scoped { f.trailing_comments(f.line_at(stmt.pos.index)) } else { '' }
			body := strings.new_builder(128, al)
			for st_id in stmt.data.block.body {
				body.write_string(f.walk_seq(a, st_id))
			}
			// dangling comment(s) inside block *before* any closing `}`
			dangling := f.leading_comments(stmt.pos.index + stmt.pos.len, f.indents())
			body.write_string(dangling)
			f.indent--
			indents = f.indents()
			if stmt.data.block.is_scoped {
				if stmt.data.block.body.len == 0 && dangling == '' && brace_trailing == '' {
					sb.write_string('${indents}{}\n'@(al))
				} else {
					sb.write_string('${indents}{${brace_trailing}\n'@(al))
					sb.write_string(body.clone(al))
					sb.write_string('${indents}}\n'@(al))
				}
			} else {
				sb.write_string(body.clone(al))
			}
		}
		.decl {
			d := stmt.data.decl
			// keep `fn name()` and `name :: fn name()` user style
			if a.expr(d.value).kind == .fn_expr && f.is_fn_keyword_at(stmt.pos.index) {
				sb.write_string('${indents}${f.expr(a, d.value)}${f.trailing_comments(stmt.pos.line)}\n'@(al))
			} else {
				pub_str := if d.is_pub { w.c_pub_decl_prefix } else { '' }
				is_const :: d.hints.has(.const)
				head :: if d.type_hint_tid > 0 && !f.types_reg.is_unknown(d.type_hint_tid) {
					// `x :<type>: ..` (const) or `x :<type>= ..` (mutable)
					sep :: if is_const { ':' } else { '=' }
					'${d.ident} :${f.type(a, d.type_hint_tid)}${sep}'@(al)
				} else {
					assign :: if is_const { '::' } else { ':=' }
					'${d.ident} ${assign}'@(al)
				}
				expr := if d.foreign_lib != '' {
					parts := []string{@allocator: al}
					parts << '\$foreign'
					parts << d.foreign_lib
					if d.foreign_getter {
						parts << 'fn'
					}
					if d.foreign_getter || (d.foreign_symbol != '' && d.foreign_symbol != d.ident) {
						parts << "'${d.foreign_symbol}'"@(al)
					}
					parts.join(' ', al)
				} else {
					f.col = int(indents.len) + int(head.len) + 1
					f.expr(a, strip_redundant_cast(a, f.types_reg, d.value, d.type_hint_tid))
				}
				sb.write_string('${indents}${pub_str}${head} ${expr}${f.trailing_comments(a.stmt_end_line(id, stmt.pos.line))}\n'@(al))
			}
		}
		.assert_stmt {
			f.col = int(indents.len) + int('assert '.len)
			expr := f.expr(a, stmt.data.es.expr)
			message :: if stmt.data.es.message == c_nothing {
				''
			} else {
				', ${f.expr(a, stmt.data.es.message)}'@(al)
			}
			sb.write_string('${indents}assert ${expr}${message}${f.trailing_comments(a.stmt_end_line(id, stmt.pos.line))}\n'@(al))
		}
		.print_stmt {
			kind :: print_kind_name(stmt.data.print.print_kind)
			f.col = int(indents.len) + int(kind.len) + 1
			expr := f.expr(a, stmt.data.print.expr)
			sb.write_string('${indents}${kind}(${expr})${f.trailing_comments(a.stmt_end_line(id, stmt.pos.line))}\n'@(al))
		}
		.for_stmt {
			header :: f.for_header(a, stmt)
			label := if stmt.data.for.label != '' { '${stmt.data.for.label}: '@(al) } else { '' }
			sb.write_string('${indents}${label}${header} ${f.braced_body(a, stmt.data.for.stmt_body, indents)}\n'@(al))
		}
		.expr_stmt {
			f.col = int(indents.len)
			sb.write_string('${indents}${f.expr(a, stmt.data.es.expr)}${f.trailing_comments(a.stmt_end_line(id, stmt.pos.line))}\n'@(al))
		}
		.return_stmt {
			expr := ''
			if stmt.data.es.expr != c_nothing {
				f.col = int(indents.len) + int('return '.len)
				expr = ' ${f.expr(a, stmt.data.es.expr)}'@(al)
			}
			sb.write_string('${indents}return${expr}${f.trailing_comments(a.stmt_end_line(id, stmt.pos.line))}\n'@(al))
		}
		.break_stmt {
			label := if stmt.data.scoperef.label != '' { ' ${stmt.data.scoperef.label}'@(al) } else { '' }
			sb.write_string('${indents}break${label}${f.trailing_comments(stmt.pos.line)}\n'@(al))
		}
		.continue_stmt {
			label :: if stmt.data.scoperef.label != '' { ' ${stmt.data.scoperef.label}'@(al) } else { '' }
			sb.write_string('${indents}continue${label}${f.trailing_comments(stmt.pos.line)}\n'@(al))
		}
		.struct_decl {
			sd := a.struct_decl_data(stmt)
			fields := strings.new_builder(128, al)
			f.indent++
			indents = f.indents()
			f.last_emitted_line = f.line_at(stmt.pos.index)
			max_ident := 0
			for field in sd.struct_fields {
				if int(field.ident.len) > max_ident {
					max_ident = int(field.ident.len)
				}
			}
			for i, field in sd.struct_fields {
				lead := f.leading_comments(field.pos.index, indents)
				fields.write_string(lead)
				// blank lines between fields is kept
				if i > 0 && f.is_source_blank_before(field.pos.index) {
					fields.write_string('\n')
				}
				pad := ' '.repeat(max_ident - int(field.ident.len) + 1, al)
				default :: if field.default_id != c_nothing {
					' = ${f.expr(a, field.default_id)}'@(al)
				} else {
					''
				}
				fattr :: if s := f.attributes_str(a, field.attributes) { ' ${s}'@(al) } else { '' }
				fields.write_string('${indents}${field.ident}${pad}${f.type(a, field.tid)}${default}${fattr}${f.trailing_comments(field.pos.line)}\n'@(al))
				f.last_emitted_line = field.pos.line
			}
			fields.write_string(f.leading_comments(stmt.pos.index + stmt.pos.len - 1, indents))
			f.indent--
			indents = f.indents()
			keyword :: if sd.is_union { w.c_keyword_union_ident } else { w.c_keyword_struct_ident }
			pub_str := if sd.is_pub { w.c_pub_decl_prefix } else { '' }
			attr := ''
			if !sd.attributes.is_empty() {
				parts := []string{@allocator: al}
				for attribute in sd.attributes {
					if attribute.ident == '' {
						continue
					}
					if attribute.value != c_nothing {
						parts << '${attribute.ident}: ${f.expr(a, attribute.value)}'@(al)
					} else {
						parts << attribute.ident
					}
				}
				attr = '${indents}@[${parts.join('; ', al)}]\n'@(al)
			}
			body := fields.clone(al)
			open_close :: if body == '' { '{}' } else { '{\n${body}${indents}}'@(al) }
			closing_line := f.line_at(stmt.pos.index + stmt.pos.len - 1)
			tps := f.poly_param_decls(a, sd.poly_params)
			sb.write_string('${attr}${indents}${pub_str}${keyword} ${sd.ident}${tps} ${open_close}${f.trailing_comments(closing_line)}\n'@(al))
		}
		.enum_decl {
			ed := a.enum_decl_data(stmt)
			fields := strings.new_builder(128, al)
			f.indent++
			indents = f.indents()
			f.last_emitted_line = f.line_at(stmt.pos.index)
			max_enum_ident := 0
			for field in ed.enum_fields {
				if field.value_id != c_nothing && int(field.ident.len) > max_enum_ident {
					max_enum_ident = int(field.ident.len)
				}
			}
			for field in ed.enum_fields {
				fields.write_string(f.leading_comments(field.pos.index, indents))
				if field.value_id != c_nothing {
					pad :: ' '.repeat(max_enum_ident - int(field.ident.len) + 1, al)
					fields.write_string('${indents}${field.ident}${pad}= ${f.expr(a, field.value_id)}${f.trailing_comments(field.pos.line)}\n'@(al))
				} else {
					fields.write_string('${indents}${field.ident}${f.trailing_comments(field.pos.line)}\n'@(al))
				}
				f.last_emitted_line = field.pos.line
			}
			fields.write_string(f.leading_comments(stmt.pos.index + stmt.pos.len - 1, indents))
			f.indent--
			indents = f.indents()
			as_str :: if ed.as_prim != .int { ' as ${ed.as_prim.name()}'@(al) } else { '' }
			pub_str := if ed.is_pub { w.c_pub_decl_prefix } else { '' }
			tps :: f.poly_param_decls(a, ed.poly_params)
			attr :: if s := f.attributes_str(a, ed.attributes) { '${indents}${s}\n'@(al) } else { '' }
			sb.write_string('${attr}${indents}${pub_str}${w.c_keyword_enum_ident} ${ed.ident}${tps}${as_str} {\n${fields.clone(al)}${indents}}\n'@(al))
		}
		.alias_decl {
			ad :: stmt.data.alias_decl
			pub_str :: if ad.is_pub { w.c_pub_decl_prefix } else { '' }
			if attr := f.attributes_str(a, ad.attributes) {
				sb.write_string('${indents}${attr}\n'@(al))
			}
			sb.write_string('${indents}${pub_str}${w.c_keyword_alias_ident} ${ad.ident} = ${f.type(a, ad.target_tid)}${f.trailing_comments(stmt.pos.line)}\n'@(al))
		}
		.error_stmt {
			sb.write_string('${indents} // Error\n'@(al))
		}
		.semicolon {
			// NOTE: For now we just omit printing `;`.
			// wfmt should put each statement on its own line, this may or may not change at some point
		}
		.c_block {
			if stmt.data.cblock.is_test {
				sb.write_string('${indents}\$test {\n'@(al))
			} else {
				sb.write_string('${indents}\$c ${stmt.data.cblock.lib} {\n'@(al))
			}
			for line in stmt.data.cblock.lines {
				sb.write_string('${indents}\t${line}\n'@(al))
			}
			sb.write_string('${indents}}\n'@(al))
		}
		.comptime_stmt {
			ct :: stmt.data.ct
			inner :: a.stmt(ct.stmt_body)
			name :: ct_ident_name(ct.ct_ident)
			if ct.ct_ident == .import {
				// formats all of `$import ... (as ...)`
				sb.write_string(f.walk(a, ct.stmt_body))
			} else if ct.ct_ident == .if {
				ifx := if inner.kind == .expr_stmt { a.expr(inner.data.es.expr) } else { Expr{kind: .nil_lit} }
				body :: if ifx.kind == .if_expr {
					f.comptime_if(a, ifx)
				} else {
					f.walk(a, ct.stmt_body).trim_space(al)
				}
				sb.write_string('${indents}${body}\n'@(al))
			} else if ct.ct_ident == .load || ct.ct_ident == .code {
				arg := if inner.kind == .expr_stmt { f.expr(a, inner.data.es.expr) } else { '' }
				sb.write_string('${indents}\$${name} ${arg}${f.trailing_comments(stmt.pos.line)}\n'@(al))
			} else if ct.ct_ident == .for {
				sb.write_string('${indents}\$${f.walk(a, ct.stmt_body).trim_left(' \t', al)}'@(al))
			} else {
				// `$println`/`$print`/`$eprintln`/`$eprint`/`$error`
				arg :: if inner.kind == .expr_stmt { f.expr(a, inner.data.es.expr) } else { '' }
				sb.write_string('${indents}\$${name}${arg}${f.trailing_comments(stmt.pos.line)}\n'@(al))
			}
		}
		.import_stmt {
			src := stmt.data.import.source_string(al)
			// `$import x.y` alias applies to the last segment so `as y` is redundant
			if src.all_after_last('.', al) == stmt.data.import.alias_name {
				sb.write_string('${indents}\$import ${src}${f.trailing_comments(stmt.pos.line)}\n'@(al))
			} else {
				sb.write_string('${indents}\$import ${src} as ${stmt.data.import.alias_name}${f.trailing_comments(stmt.pos.line)}\n'@(al))
			}
		}
		.context_push {
			sb.write_string('${indents}push_context ${f.walk(a, stmt.data.defer.stmt_body).trim_left(' \t', al)}'@(al))
		}
		.defer_stmt {
			mode_suffix :: if stmt.data.defer.defer_fn_mode { '(fn)' } else { '' }
			sb.write_string('${indents}defer${mode_suffix} ${f.walk(a, stmt.data.defer.stmt_body).trim_left(' \t', al)}'@(al))
		}
		.mark {
			if stmt.data.mark.mark_kind != .deleted {
				panic('Undecided behavior at MarkStmt ${mark_kind_name(stmt.data.mark.mark_kind)}')
			}
		}
	}
	return sb.clone(al)
}

// comptime_if formats `e` as a `$if` / `$else $if` / `$else`.
fn (f &Fmt) comptime_if(a &Ast, e Expr) string {
	al := f.allocator
	ie :: e.data.if
	cond_str :: if ie.unwrap_ident != '' {
		'${ie.unwrap_ident} := ${f.expr(a, ie.cond)}'@(al)
	} else {
		f.expr(a, ie.cond)
	}
	sb := strings.new_builder(128, al)
	sb.write_string('\$if ${cond_str} ${f.branch_body(a, ie.body, ie.is_expr)}'@(al))
	for el in ie.elseif {
		sb.write_string(' \$else \$if ${f.expr(a, el.cond)} ${f.branch_body(a, el.body, ie.is_expr)}'@(al))
	}
	if ie.else_id != c_nothing {
		sb.write_string(' \$else ${f.branch_body(a, ie.else_id, ie.is_expr)}'@(al))
	}
	return sb.clone(al)
}

fn (f &Fmt) infix(a &Ast, e Expr) string {
	al := f.allocator
	chain := []Expr{@allocator: al}
	node := e
	for {
		chain << node
		left :: a.expr(node.data.infix.left)
		if left.kind == .infix {
			node = left
		} else {
			break
		}
	}
	sb := strings.new_builder(64, al)
	sb.write_string(f.expr(a, node.data.infix.left))
	for i := chain.len - 1; i >= 0; i-- {
		n :: chain[i]
		sb.write_string(' ${n.data.infix.operator.lexeme} ${f.expr(a, n.data.infix.right)}'@(al))
	}
	chain.free()
	return sb.clone(al)
}

struct ChainPart {
	op      string
	operand string
}

struct SplitLogicalRetRes {
	head  string
	parts []ChainPart
}

fn (f &Fmt) split_logical(a &Ast, e Expr) SplitLogicalRetRes {
	al :: f.allocator
	prec :: e.data.infix.operator.precedence()
	chain := []Expr{@allocator: al}
	node := e
	for {
		chain << node
		left := a.expr(node.data.infix.left)
		if left.kind == .infix && left.data.infix.operator.precedence() == prec {
			node = left
		} else {
			break
		}
	}
	head :: f.expr(a, node.data.infix.left)
	parts := []ChainPart{cap: chain.len, @allocator: al}
	for i := chain.len - 1; i >= 0; i-- {
		n :: chain[i]
		parts << ChainPart{
			op:      n.data.infix.operator.lexeme
			operand: f.expr(a, n.data.infix.right)
		}
	}
	chain.free()
	return SplitLogicalRetRes{
		head:  head
		parts: parts
	}
}

fn (f &Fmt) wrap_cond(a &Ast, cond_id ExprId, start_col int) string {
	al := f.allocator
	inline :: f.expr(a, cond_id)
	cond := a.expr(cond_id)
	if cond.kind != .infix {
		return inline
	}
	// `+ 2` for trailing ` {`
	prec :: cond.data.infix.operator.precedence()
	if (prec != .cond_or && prec != .cond_and) || start_col + int(inline.len) + 2 <= c_max_line_width {
		return inline
	}
	sl :: f.split_logical(a, cond)
	head := sl.head
	parts :: sl.parts
	if parts.len == 0 {
		return inline
	}
	cont_indent :: c_indent.repeat(f.indent + 1, al)
	sb := strings.new_builder(int(inline.len) + parts.len * int(cont_indent.len), al)
	sb.write_string(head)
	col := start_col + int(head.len)
	for i, p in parts {
		piece_len :: 1 + int(p.op.len) + 1 + int(p.operand.len)
		reserve :: if i == parts.len - 1 { 2 } else { 0 } // trailing ` {`
		if col + piece_len + reserve > c_max_line_width {
			sb.write_string('\n${cont_indent}${p.op} ${p.operand}'@(al))
			col = int(cont_indent.len) + int(p.op.len) + 1 + int(p.operand.len)
		} else {
			sb.write_string(' ${p.op} ${p.operand}'@(al))
			col += piece_len
		}
	}
	return sb.clone(al)
}

fn (f &Fmt) match_case_value(a &Ast, match_id ExprId, cond_id ExprId) string {
	cond :: a.expr(cond_id)
	if cond.kind == .infix {
		if cond.data.infix.operator.kind == .or {
			right := a.expr(cond.data.infix.right)
			if right.kind == .infix && right.data.infix.operator.kind == .eq && right.data.infix.left == match_id {
				return '${f.match_case_value(a, match_id, cond.data.infix.left)}, ${f.expr(a, right.data.infix.right)}'@(f.allocator)
			}
		}
		return f.expr(a, cond.data.infix.right)
	}
	return f.expr(a, cond_id)
}

// poly_args_str formats a `.<T, ...>` type argument list, `''` if `poly_args` is empty.
fn (f &Fmt) poly_args_str(a &Ast, poly_args []types.TypeId) string {
	al := f.allocator
	if poly_args.len == 0 {
		return ''
	}
	tparts := []string{cap: poly_args.len, @allocator: al}
	for ta in poly_args {
		tparts << f.type(a, ta)
	}
	return '.<${tparts.join(', ', al)}>'@(al)
}

// or_str formats the ` or { ... }` block `or_block`.
fn (f &Fmt) or_str(a &Ast, or_block StmtId) string {
	al := f.allocator
	if inline := f.inline_block(a, or_block) {
		return ' or ${inline}'@(al)
	}
	return ' or ${f.walk(a, or_block).trim_left(' \t', al).trim_right('\n', al)}'@(al)
}

pub fn (f &Fmt) expr(a &Ast, id ExprId) string {
	if id == c_nothing {
		return ''
	}
	al := f.allocator
	e := a.expr(id)
	match e.kind {
		.nil_lit {
			return if e.is_none { 'none' } else { 'nil' }
		}
		.basic_lit {
			lit := e.data.lit
			match lit.lit_kind {
				.integer, .float, .bool {
					return lit.value
				}
				.string, .cstring {
					prefix := if lit.lit_kind == .cstring { 'c' } else { '' }
					if lit.is_raw {
						// raw strings can not contain their own delimiter
						delim := if lit.value.contains("'") { '"' } else { "'" }
						return 'r${delim}${lit.value}${delim}'@(al)
					}
					if lit.raw != '' {
						// `raw` is source as written
						delim := if raw_has_single_quote(lit.raw) { '"' } else { "'" }
						return '${prefix}${delim}${lit.raw}${delim}'@(al)
					}
					delim := if lit.value.contains("'") { '"' } else { "'" }
					return '${prefix}${delim}${f.escape_string_value(lit.value, delim.str[0])}${delim}'@(al)
				}
				.rune {
					return '`${lit.value}`'@(al)
				}
			}
		}
		.string_inter {
			si := a.sinter_data(e)
			s := '${si.delim}${f.inter_part(a.sinter_data(e), 0)}'@(al)
			for i, expr_id in si.exprs {
				fmt_spec := if i < si.fmts.len { si.fmts[i] } else { '' }
				colon := if fmt_spec != '' { ':${fmt_spec}'@(al) } else { '' }
				s = '${s}\${${f.expr(a, expr_id)}${colon}}${f.inter_part(a.sinter_data(e), i + 1)}'@(al)
			}
			s = '${s}${si.delim}'@(al)
			// postfix `@`
			if si.is_comptime {
				s = '${s}@comptime'@(al)
			} else if si.is_temp {
				s = '${s}@temp'@(al)
			} else if si.is_error {
				s = '${s}@error'@(al)
			} else if si.at_expr != c_nothing {
				s = '${s}@(${f.expr(a, si.at_expr)})'@(al)
			}
			return s
		}
		.struct_init {
			return f.struct_init(a, e)
		}
		.array_init {
			return f.array_init(a, e)
		}
		.map_init {
			return f.map_init(a, e)
		}
		.ident {
			return e.data.ident.value
		}
		.infix {
			return f.infix(a, e)
		}
		.prefix {
			return '${e.data.prefix.operator.lexeme}${f.expr(a, e.data.prefix.right)}'@(al)
		}
		.assign {
			ie := e.data.infix
			if ie.src_op.kind == .plus_plus || ie.src_op.kind == .dash_dash {
				// postfix `i++` / `i--` as before desugaring to `i = i + 1`
				return '${f.expr(a, ie.left)}${ie.src_op.lexeme}'@(al)
			}
			if ie.src_op.kind == .unknown || ie.src_op.kind == .assign {
				return '${f.expr(a, ie.left)} ${ie.operator.lexeme} ${f.expr(a, ie.right)}'@(al)
			}
			rhs := a.expr(ie.right)
			operand := if rhs.kind == .infix {
				f.expr(a, rhs.data.infix.right)
			} else {
				f.expr(a, ie.right)
			}
			return '${f.expr(a, ie.left)} ${ie.src_op.lexeme} ${operand}'@(al)
		}
		.call {
			return f.call_expr(a, e)
		}
		.index {
			or_str := if e.data.index.or_block != c_nothing { f.or_str(a, e.data.index.or_block) } else { '' }
			return '${f.expr(a, e.data.index.left)}[${f.expr(a, e.data.index.right)}]${or_str}'@(al)
		}
		.fn_expr {
			return f.fn_expr(a, e)
		}
		.member {
			if e.data.ident.dyn_ident != c_nothing {
				return '${f.expr(a, e.data.ident.left)}.\$(${f.expr(a, e.data.ident.dyn_ident)})'@(al)
			}
			return '${f.expr(a, e.data.ident.left)}.${e.data.ident.value}'@(al)
		}
		.group {
			return '(${f.expr(a, e.data.group.left)})'@(al)
		}
		.error_expr {
			return '/* Error: ${e.data.err.text.replace('\n', ' ', al)} */'@(al)
		}
		.comptime_expr {
			ct := e.data.ct
			name :: ct_ident_name(ct.ct_ident)
			if ct.ct_ident == .sizeof && ct.poly_args.len == 1 {
				return '\$sizeof(${f.type(a, ct.poly_args[0])})'@(al)
			}
			if ct.ct_ident == .type_arg {
				return f.type(a, ct.poly_args[0])
			}
			if ct.ct_ident == .typeof && ct.poly_args.len == 1 {
				return '\$typeof(${f.type(a, ct.poly_args[0])})'@(al)
			}
			if ct.left == c_nothing {
				// expression with no operands (e.g. `$returned`)
				return '\$${name}'@(al)
			}
			if ct.ct_ident == .typeof {
				return '\$typeof(${f.expr(a, ct.left)})'@(al)
			}
			if ct.ct_ident == .to {
				tparts := []string{cap: ct.poly_args.len, @allocator: al}
				for ta in ct.poly_args {
					tparts << f.type(a, ta)
				}
				return '\$to.<${tparts.join(', ', al)}>(${f.expr(a, ct.left)})'@(al)
			}
			inner := a.expr(ct.left)
			if inner.kind == .if_expr {
				return f.comptime_if(a, inner)
			}
			if inner.kind == .group {
				return '\$${name}${f.expr(a, ct.left)}'@(al)
			}
			return '\$${name} ${f.expr(a, ct.left)}'@(al)
		}
		.context_expr {
			return 'context'
		}
		.enum_value {
			return '.${e.data.ident.value}'@(al)
		}
		.comptime_const {
			return '@${e.data.ct_const.namespace}.${e.data.ct_const.value}'@(al)
		}
		.cast_expr {
			return '${f.type(a, e.data.group.tid)}(${f.expr(a, e.data.group.left)})'@(al)
		}
		.if_expr {
			return f.if_expr(a, e)
		}
		.mark {
			if e.data.mark.mark_kind != .deleted {
				panic('Undecided behavior at MarkExpr ${mark_kind_name(e.data.mark.mark_kind)}')
			}
			return ''
		}
		.chan_expr {
			return f.chan_expr(a, e)
		}
	}
	return ''
}

// chan_expr formats `chan T{cap: <n>}`, `<-ch`, `ch <- x` and `select { ... }`.
fn (f &Fmt) chan_expr(a &Ast, e Expr) string {
	al := f.allocator
	ce :: e.data.chan
	or_str :: if ce.or_block != c_nothing {
		f.or_str(a, ce.or_block)
	} else if ce.propagate == .option {
		'?'
	} else if ce.propagate == .error {
		'!'
	} else {
		''
	}
	match ce.chan_kind {
		.init {
			cap :: if ce.cap_id != c_nothing { '${w.c_chan_cap_field}: ${f.expr(a, ce.cap_id)}'@(al) } else { '' }
			return 'chan ${f.type(a, ce.elem_tid)}{${cap}}'@(al)
		}
		.pop {
			return '<-${f.expr(a, ce.right)}${or_str}'@(al)
		}
		.push {
			return '${f.expr(a, ce.left)} <- ${f.expr(a, ce.right)}${or_str}'@(al)
		}
		.select {
			indents :: f.indents()
			sb := strings.new_builder(128, al)
			sb.write_string('select {\n')
			f.indent++
			inner_indents :: f.indents()
			for branch in ce.branches {
				head :: match branch.kind {
					.pop_decl { '${branch.ident} := ${f.expr(a, branch.expr)}'@(al) }
					.pop_assign { '${f.expr(a, branch.left)} = ${f.expr(a, branch.expr)}'@(al) }
					.push, .timeout { f.expr(a, branch.expr) }
					.else { 'else' }
				}
				sb.write_string('${inner_indents}${head} ${f.branch_body(a, branch.body, false)}\n'@(al))
			}
			f.indent--
			sb.write_string('${indents}}'@(al))
			out :: sb.clone(al)
			sb.free()
			return out
		}
	}
	return ''
}

// struct_init formats a struct/union init, the `UnionOrStructInitExpr` arm of the host's `expr`.
fn (f &Fmt) struct_init(a &Ast, e Expr) string {
	al := f.allocator
	si := e.data.struct_ini
	targs :: f.poly_args_str(a, si.poly_args)
	ident :: if si.origin_scope_id != '' {
		'${si.origin_scope_id.all_after_last('.', al)}.${si.value}${targs}'@(al)
	} else {
		'${si.value}${targs}'@(al)
	}
	if si.value == w.c_deferred_struct_type_ident {
		// trailing_comments struct params syntax `fn(pos, key: val, ...)`
		prev_inline := f.force_inline
		f.force_inline = true
		pairs := []string{cap: si.kvs.len, @allocator: al}
		for kv in si.kvs {
			pairs << '${f.expr(a, kv.key)}: ${f.expr(a, kv.value)}'@(al)
		}
		f.force_inline = prev_inline
		return pairs.join(', ', al)
	}
	if si.kvs.len == 0 {
		return '${ident}{}'@(al)
	}
	col :: f.col
	keys := []string{cap: si.kvs.len, @allocator: al}
	for kv_pairs in si.kvs {
		keys << f.expr(a, kv_pairs.key)
	}

	comment_idx :: f.comment_idx
	last_emitted_line :: f.last_emitted_line
	prev_inline :: f.force_inline
	f.force_inline = true
	pairs := []string{cap: si.kvs.len, @allocator: al}
	for i, kv_pairs in si.kvs {
		if keys[i] == w.c_spread_init_key {
			pairs << '...${f.expr(a, kv_pairs.value)}'@(al)
			continue
		}
		pairs << '${keys[i]}: ${f.expr(a, kv_pairs.value)}'@(al)
	}
	f.force_inline = prev_inline
	inline := '${ident}{${pairs.join(', ', al)}}'@(al)
	if f.init_inline(e.pos.index, inline) {
		return inline
	}
	f.comment_idx = comment_idx
	f.last_emitted_line = last_emitted_line
	field_indent := c_indent.repeat(f.indent + 1, al)
	max_key := 0
	for key in keys {
		if key == w.c_spread_init_key {
			// `...<expr>` spread entries have no `:` so they do not need aligning
			continue
		}
		if int(key.len) > max_key {
			max_key = int(key.len)
		}
	}
	sb := strings.new_builder(64, al)
	sb.write_string('${ident}{\n'@(al))
	for i, kv_pairs in si.kvs {
		key_pos :: a.expr(kv_pairs.key).pos
		// keep comments between init fields
		if f.comment_idx < f.comments.len && f.comments[f.comment_idx].pos.index < key_pos.index {
			c :: f.comments[f.comment_idx]
			gap :: if f.is_source_blank_before(c.pos.index) { 2 } else { 1 }
			f.last_emitted_line = c.pos.line - gap
		}
		sb.write_string(f.leading_comments(key_pos.index, field_indent))
		if keys[i] == w.c_spread_init_key {
			f.col = int(field_indent.len) + int(keys[i].len)
			f.indent++
			value := f.expr(a, kv_pairs.value)
			f.indent--
			sb.write_string('${field_indent}...${value}${f.trailing_comments(key_pos.line)}\n'@(al))
			continue
		}
		pad :: ' '.repeat(max_key - int(keys[i].len) + 1, al)
		f.col = int(field_indent.len) + int(keys[i].len) + 1 + int(pad.len)
		// nested blocks in e.g. `or { }` should indent relative to fields
		f.indent++
		value :: f.expr(a, kv_pairs.value)
		f.indent--
		sb.write_string('${field_indent}${keys[i]}:${pad}${value}${f.trailing_comments(key_pos.line)}\n'@(al))
	}
	sb.write_string('${f.indents()}}'@(al))
	f.col = col
	return sb.clone(al)
}

// array_init formats an array init, the `ArrayInitExpr` arm of the host's `expr`.
fn (f &Fmt) array_init(a &Ast, e Expr) string {
	al := f.allocator
	ai := e.data.array_ini
	if !ai.is_fixed && ai.tid > 0 && !f.types_reg.is_unknown(ai.tid) {
		// `[]<elem>{cap: .., len: .., init: .., @allocator: ..}` (no element list)
		parts := []string{@allocator: al}
		if ai.cap_id != c_nothing {
			parts << 'cap: ${f.expr(a, ai.cap_id)}'@(al)
		}
		if ai.len_id != c_nothing {
			parts << 'len: ${f.expr(a, ai.len_id)}'@(al)
		}
		if ai.init_id != c_nothing {
			parts << 'init: ${f.array_entry(a, ai.init_id, ai.tid)}'@(al)
		}
		if ai.alloc_id != c_nothing {
			parts << '${w.c_at_allocator_key}: ${f.expr(a, ai.alloc_id)}'@(al)
		}
		return '[]${f.type(a, ai.tid)}{${parts.join(', ', al)}}'@(al)
	}
	// short `[e1, e2]` or fixed `[<len>]<elem>{e1, e2}` / `{init: <expr>}`
	open := '['
	close := ']'
	hint :: array_init_elem_hint(a, f.types_reg, e)
	elem_type := hint.tid
	keep_first_cast := hint.first_states_type
	if ai.is_fixed {
		open = '[${f.expr(a, ai.len_id)}]${f.type(a, elem_type)}{'@(al)
		close = '}'
	}
	if ai.is_fixed && ai.init_id != c_nothing {
		return '${open}init: ${f.array_entry(a, ai.init_id, elem_type)}${close}'@(al)
	}
	if ai.exprs.len == 0 {
		return '${open}${close}'@(al)
	}
	col := f.col
	prev_inline :: f.force_inline
	f.force_inline = true
	first_enum_chain := array_first_enum_chain(a, e, al)
	els := []string{cap: ai.exprs.len, @allocator: al}
	for i, ex in ai.exprs {
		if i == 0 && keep_first_cast {
			els << f.expr(a, ex)
			continue
		}
		if ai.is_fixed {
			els << f.array_entry(a, ex, elem_type)
			continue
		}
		if i > 0 {
			if field := enum_tail_shorthand(a, ex, first_enum_chain, al) {
				els << field
				continue
			}
		}
		els << f.expr(a, strip_redundant_cast(a, f.types_reg, ex, elem_type))
	}
	f.force_inline = prev_inline
	inline :: '${open}${els.join(', ', al)}${close}'@(al)
	counts := f.array_line_counts(a, ai.exprs)
	cols := f.array_pick_cols(counts, els)

	one_row :: counts.len <= 1 || cols >= els.len
	close_index := f.literal_close(e.pos.index, ai.is_fixed)
	if close_index > 0 && f.has_comment_in(e.pos.index, close_index) {
		return f.array_commented(a, ai.exprs, els, open, close, e.pos.index, close_index)
	}
	if f.force_inline || (one_row && col + int(inline.len) <= c_max_line_width) {
		return inline
	}
	return f.array_grid(els, cols, open, close)
}

// map_init formats a map init, the `MapInitExpr` arm of the host's `expr`.
fn (f &Fmt) map_init(a &Ast, e Expr) string {
	al := f.allocator
	mi :: e.data.map_ini
	if mi.kvs.len == 0 {
		map_type :: '#[${f.type(a, mi.key_tid)}]${f.type(a, mi.value_tid)}'@(al)
		if mi.alloc_id != c_nothing {
			return '${map_type}{${w.c_at_allocator_key}: ${f.expr(a, mi.alloc_id)}}'@(al)
		}
		return '${map_type}{}'@(al)
	}
	comment_idx :: f.comment_idx
	last_emitted_line :: f.last_emitted_line
	prev_inline :: f.force_inline
	f.force_inline = true
	hint :: map_init_kv_hint(a, e)
	pairs := []string{cap: mi.kvs.len, @allocator: al}
	for i, kv_pairs in mi.kvs {
		if i == 0 {
			// first pair dictates the key/value types
			pairs << '${f.expr(a, kv_pairs.key)}: ${f.expr(a, kv_pairs.value)}'@(al)
			continue
		}
		key :: f.expr(a, strip_redundant_cast(a, f.types_reg, kv_pairs.key, hint.key))
		value :: f.expr(a, strip_redundant_cast(a, f.types_reg, kv_pairs.value, hint.value))
		pairs << '${key}: ${value}'@(al)
	}
	f.force_inline = prev_inline
	inline := '#{${pairs.join(', ', al)}}'@(al)
	if f.init_inline(e.pos.index, inline) {
		return inline
	}
	f.comment_idx = comment_idx
	f.last_emitted_line = last_emitted_line
	field_indent := c_indent.repeat(f.indent + 1, al)
	sb := strings.new_builder(64, al)
	sb.write_string('#{\n')
	for i, pair in pairs {
		key_pos :: a.expr(mi.kvs[i].key).pos
		// keep comments between pairs
		if f.comment_idx < f.comments.len && f.comments[f.comment_idx].pos.index < key_pos.index {
			c :: f.comments[f.comment_idx]
			gap :: if f.is_source_blank_before(c.pos.index) { 2 } else { 1 }
			f.last_emitted_line = c.pos.line - gap
		}
		sb.write_string(f.leading_comments(key_pos.index, field_indent))
		sb.write_string('${field_indent}${pair}${f.trailing_comments(key_pos.line)}\n'@(al))
	}
	sb.write_string('${f.indents()}}'@(al))
	return sb.clone(al)
}

// call_expr formats a call, the `CallExpr` arm of the host's `expr`.
fn (f &Fmt) call_expr(a &Ast, e Expr) string {
	al := f.allocator
	ce := e.data.call
	targs := f.poly_args_str(a, ce.poly_args)
	// keep named args per line if the source also does
	named_multiline := ''
	if !f.force_inline && ce.exprs.len > 0 {
		last := a.expr(ce.exprs[ce.exprs.len - 1])
		if last.kind == .struct_init && last.data.struct_ini.value == w.c_deferred_struct_type_ident
			&& !f.is_call_args_single_source_line(last.pos.index) {
			named_multiline = f.call_named_args_multiline(a, e, last, targs)
		}
	}
	args := ''
	if named_multiline == '' {
		argsb := strings.new_builder(64, al)
		argsb.write_string('(')
		for i, arg_id in ce.exprs {
			if i > 0 {
				argsb.write_string(', ')
			}
			argsb.write_string(f.expr(a, arg_id))
		}
		argsb.write_string(')')
		args = argsb.clone(al)
	}
	or_str :: if ce.or_block != c_nothing {
		f.or_str(a, ce.or_block)
	} else if ce.propagate == .option {
		'?'
	} else if ce.propagate == .error {
		'!'
	} else {
		''
	}
	spawn_str :: if ce.is_spawn { 'spawn ' } else { '' }
	if named_multiline != '' {
		return '${spawn_str}${named_multiline}${or_str}'@(al)
	}
	return '${spawn_str}${f.expr(a, ce.left)}${targs}${args}${or_str}'@(al)
}

// fn_expr formats a fn, the `FnExpr` arm of the host's `expr`.
fn (f &Fmt) fn_expr(a &Ast, e Expr) string {
	al := f.allocator
	fe := a.fn_data(e)
	receiver := ''
	if fe.is_method && fe.params.len > 0 {
		recv :: fe.params[0]
		receiver = ' (${recv.ident} ${f.type(a, recv.tid)})'@(al)
	}

	ident :: if fe.value != '' && !fe.is_anonymous {
		is_op := false
		for op in w.c_op_method_idents {
			if op == fe.value {
				is_op = true
			}
		}
		if is_op {
			' ${fe.value} '@(al)
		} else {
			' ${fe.value}${f.poly_param_decls(a, fe.poly_params)}'@(al)
		}
	} else {
		''
	}

	captures := ''
	if fe.captures.len > 0 {
		cb := strings.new_builder(32, al)
		cb.write_string(' [')
		for i, c in fe.captures {
			if i > 0 {
				cb.write_string(', ')
			}
			if c.by_ref {
				cb.write_string('&')
			}
			cb.write_string(c.ident)
		}
		cb.write_string(']')
		captures = cb.clone(al)
	}

	pb := strings.new_builder(64, al)
	pb.write_string('(')
	first := true
	for i, p in fe.params {
		if fe.is_method && i == 0 {
			continue
		}
		if !first {
			pb.write_string(', ')
		}
		first = false
		if p.is_variadic {
			prec :: f.types_reg.get(p.tid)
			elem := if prec.kind == .array {
				prec.data.wrap.value_type
			} else if prec.kind == .fixed_array {
				prec.data.fa.value_type
			} else {
				p.tid
			}
			pb.write_string('${p.ident} ...${f.type(a, elem)}'@(al))
		} else {
			pb.write_string('${p.ident} ${f.type(a, p.tid)}'@(al))
		}
	}
	pb.write_string(')')
	params :: pb.clone(al)

	type_str :: if fe.return_tid != types.c_tid_nothing && !f.types_reg.is_void(fe.return_tid) {
		' ${f.type(a, fe.return_tid)}'@(al)
	} else {
		''
	}

	aparts := []string{@allocator: al}
	for at in fe.attributes {
		if at.ident == '' {
			continue
		}
		if at.value != c_nothing {
			aparts << '${at.ident}: ${f.expr(a, at.value)}'@(al)
		} else {
			aparts << at.ident
		}
	}
	attr :: if aparts.len > 0 { '@[${aparts.join('; ', al)}]\n${f.indents()}'@(al) } else { '' }
	pub_str :: if fe.is_pub { w.c_pub_decl_prefix } else { '' }

	if fe.foreign_lib != '' {
		sym_str :: if fe.foreign_symbol != '' { " '${fe.foreign_symbol}'"@(al) } else { '' }
		return '${attr}${pub_str}fn${receiver}${captures}${ident}${params}${type_str} \$foreign ${fe.foreign_lib}${sym_str}'@(al)
	}
	outer_indents :: f.indents()
	body_stmt :: a.stmt(fe.body)
	body_open := if body_stmt.kind == .block { body_stmt.pos.index } else { e.pos.index }

	if f.has_comment_in(e.pos.index, body_open) {
		sig :: f.source_str(e.pos.index, body_open)
		f.consume_comments_until(body_open)
		body := f.walk(a, fe.body).trim_right('\n', al)
		return '${attr}${pub_str}${sig}{\n${body}\n${outer_indents}}'@(al)
	}
	modify_str := ''
	if fe.modify_body != c_nothing {
		modify_str = '\n${outer_indents}\$modify ${f.walk(a, fe.modify_body).trim_left(' \t', al).trim_right('\n', al)}'@(al)
	}
	body := f.walk(a, fe.body).trim_right('\n', al)
	head :: '${attr}${pub_str}fn${receiver}${captures}${ident}${params}${type_str}${modify_str}'@(al)
	if body.trim_space(al) == '' {
		return '${head} {}'@(al)
	}
	return '${head} {\n${body}\n${outer_indents}}'@(al)
}

// if_expr formats an `if` / `match`, the `IfExpr` arm of the host's `expr`.
fn (f &Fmt) if_expr(a &Ast, e Expr) string {
	al := f.allocator
	ie :: e.data.if
	indents :: f.indents()
	sb := strings.new_builder(128, al)
	if ie.match_expr != c_nothing {
		sb.write_string('match ${f.expr(a, ie.match_expr)} {\n'@(al))
		f.indent++
		inner_indents :: f.indents()
		close_line :: f.line_at(e.pos.index + e.pos.len - 1)
		sb.write_string(f.leading_comments(a.stmt(ie.body).pos.index, inner_indents))
		sb.write_string('${inner_indents}${f.match_case_value(a, ie.match_expr, ie.cond)} ${f.match_branch_body(a, ie.body, close_line)}\n'@(al))
		for el in ie.elseif {
			sb.write_string(f.leading_comments(a.stmt(el.body).pos.index, inner_indents))
			sb.write_string('${inner_indents}${f.match_case_value(a, ie.match_expr, el.cond)} ${f.match_branch_body(a, el.body, close_line)}\n'@(al))
		}
		if ie.else_id != c_nothing {
			sb.write_string(f.leading_comments(a.stmt(ie.else_id).pos.index, inner_indents))
			sb.write_string('${inner_indents}else ${f.match_branch_body(a, ie.else_id, close_line)}\n'@(al))
		}
		f.indent--
		sb.write_string('${indents}}'@(al))
		return sb.clone(al)
	}
	if_col :: f.col
	cond_str :: if ie.unwrap_ident != '' {
		'${ie.unwrap_ident} := ${f.expr(a, ie.cond)}'@(al)
	} else {
		f.wrap_cond(a, ie.cond, if_col + int('if '.len))
	}
	sb.write_string('if ${cond_str} ${f.branch_body(a, ie.body, ie.is_expr)}'@(al))
	for el in ie.elseif {
		el_cond :: f.wrap_cond(a, el.cond, if_col + int('} else if '.len))
		sb.write_string(' else if ${el_cond} ${f.branch_body(a, el.body, ie.is_expr)}'@(al))
	}
	if ie.else_id != c_nothing {
		sb.write_string(' else ${f.branch_body(a, ie.else_id, ie.is_expr)}'@(al))
	}
	return sb.clone(al)
}

// attributes_str formats `@[a; b: <expr>]` (attributes), returns `none` if attributes are empty.
pub fn (f &Fmt) attributes_str(a &Ast, attrs [4]Attribute) ?string {
	al := f.allocator
	if attrs.is_empty() {
		return none
	}
	parts := []string{@allocator: al}
	for attribute in attrs {
		if attribute.ident == '' {
			continue
		}
		if attribute.value != c_nothing {
			parts << '${attribute.ident}: ${f.expr(a, attribute.value)}'@(al)
		} else {
			parts << attribute.ident
		}
	}
	return '@[${parts.join('; ', al)}]'@(al)
}

// poly_param_decls formats `.<$N int, $T>` polymorphic parameters.
pub fn (f &Fmt) poly_param_decls(a &Ast, tps []PolyParamDecl) string {
	al := f.allocator
	if tps.len == 0 {
		return ''
	}
	parts := []string{cap: tps.len, @allocator: al}
	for tp in tps {
		if tp.is_value {
			parts << '\$${tp.ident} ${f.type(a, tp.value_type)}'@(al)
		} else {
			parts << '\$${tp.ident}'@(al)
		}
	}
	return '.<${parts.join(', ', al)}>'@(al)
}

pub fn (f &Fmt) type(a &Ast, tid types.TypeId) string {
	al := f.allocator
	ts := f.types_reg
	rec :: ts.get(tid)
	refs :: '&'.repeat(rec.refs, al)
	match rec.kind {
		.primitive {
			return '${refs}${f.w_type(rec.data.prim.prim)}'@(al)
		}
		.void_type {
			if refs != '' {
				return '${refs}void'@(al)
			}
			return ''
		}
		.struct_type, .union_type {
			return '${refs}${rec.data.st.ident}'@(al)
		}
		.enum_type {
			return '${refs}${rec.data.en.ident}'@(al)
		}
		.alias_type {
			return '${refs}${rec.data.al.ident}'@(al)
		}
		.deferred {
			type_name_data := rec.data.type_name
			// `thread` / `thread T` / `chan T`
			if type_name_data.scope_id == w.c_sync_scope_id && type_name_data.ident == w.c_sync_chan_ident
				&& type_name_data.poly_args.len == 1 {
				return '${refs}chan ${f.type(a, type_name_data.poly_args[0])}'@(al)
			}
			if type_name_data.scope_id == w.c_async_scope_id {
				if type_name_data.ident == w.c_async_void_thread_ident {
					return '${refs}${w.c_thread_type_ident}'@(al)
				}
				if type_name_data.ident == w.c_async_thread_ident && type_name_data.poly_args.len == 1 {
					return '${refs}${w.c_thread_type_ident} ${f.type(a, type_name_data.poly_args[0])}'@(al)
				}
			}
			return '${refs}${type_name_data.ident}${f.poly_args_str(a, type_name_data.poly_args)}'@(al)
		}
		.tref {
			return '${refs}${rec.data.type_name.ident}'@(al)
		}
		.fixed_array {
			size :: if rec.data.fa.len_expr != c_nothing {
				f.expr(a, rec.data.fa.len_expr)
			} else {
				'${rec.data.fa.len}'@(al)
			}
			return '${refs}[${size}]${f.type(a, rec.data.fa.value_type)}'@(al)
		}
		.array {
			// NOTE: not `type.ident()`
			return '${refs}[]${f.type(a, rec.data.wrap.value_type)}'@(al)
		}
		.map_type {
			return '${refs}#[${f.type(a, rec.data.mp.key_type)}]${f.type(a, rec.data.mp.value_type)}'@(al)
		}
		.option {
			return '?${f.type(a, rec.data.wrap.value_type)}'@(al)
		}
		.result {
			return '!${f.type(a, rec.data.wrap.value_type)}'@(al)
		}
		.poly_param {
			return '${refs}\$${rec.data.type_name.ident}'@(al)
		}
		.poly_value {
			if rec.data.poly.expr != 0 {
				return f.expr(a, rec.data.poly.expr)
			}
			return '${rec.data.poly.value}'@(al)
		}
		.fn_type {
			return '${refs}${f.fn_type_ident(a, tid)}'@(al)
		}
		else {
			// `String`, `Rune`, `Nil`, `Err`, `FFILib`
			return ts.ident(tid)
		}
	}
}

// fn_type_ident returns `fn (<params>) <return>` for fn type `tid`.
fn (f &Fmt) fn_type_ident(a &Ast, tid types.TypeId) string {
	al := f.allocator
	ts := f.types_reg
	rec :: ts.get(tid)
	sb := strings.new_builder(32, al)
	sb.write_string('fn (')
	for i, param in rec.data.fnt.params {
		if param.ident != '' {
			sb.write_string('${param.ident} '@(al))
		}
		sb.write_string(f.type(a, param.tid))
		if i < rec.data.fnt.params.len - 1 {
			sb.write_string(', ')
		}
	}
	sb.write_string(')')
	if rec.data.fnt.return_type != types.c_tid_nothing {
		rt := f.type(a, rec.data.fnt.return_type)
		if rt != '' {
			sb.write_string(' ')
			sb.write_string(rt)
		}
	}
	return sb.clone(al)
}

pub fn (f &Fmt) w_type(p types.Prim) string {
	return p.name()
}
