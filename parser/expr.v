// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
import w.lexer
import w.token
import w.types

const c_string_at_markers = '`@(<allocator>)`, `@temp`, `@error` and `@comptime`'

pub fn number_expr(prefix string, tok token.Token) ast.Expr {
	$if trace_parser ? {
		// $if trace_parser ? {
		// 	p.trace('>', @FN)
		// 	defer(fn) { p.trace('<', @FN) }
		// }
		eprintln('> ${@FN} prefix: "${prefix}"')
		defer(fn) { eprintln('< ${@FN} prefix: "${prefix}"') }
	}
	lit := tok.lexeme

	kind := if lit.index_any('.eE') >= 0 && lit[..2] !in ['0x', '0X', '0o', '0O', '0b', '0B']! {
		ast.BasicLitKind.float
	} else {
		ast.BasicLitKind.integer
	}
	return ast.BasicLitExpr{
		pos:   tok.pos()
		kind:  kind
		value: prefix + lit
	}
}

pub fn primary_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	defer { p.next() }
	match tok.kind {
		.number {
			return p.ast.make_expr(number_expr('', tok))
		}
		.string {
			return p.string_expr()
		}
		.rune {
			return p.ast.make_expr(ast.BasicLitExpr{
				pos:   tok.pos()
				kind:  .rune
				value: tok.lexeme.all_after('`').all_before_last('`')
			})
		}
		.ident {
			return p.ident_expr()
		}
		.key_nil {
			return p.ast.make_expr(ast.NilExpr{
				pos: tok.pos()
			})
		}
		.key_none {
			return p.ast.make_expr(ast.NilExpr{
				pos:     tok.pos()
				is_none: true
			})
		}
		.key_true {
			return p.ast.make_expr(ast.BasicLitExpr{
				pos:   tok.pos()
				kind:  .bool
				value: 'true'
			})
		}
		.key_false {
			return p.ast.make_expr(ast.BasicLitExpr{
				pos:   tok.pos()
				kind:  .bool
				value: 'false'
			})
		}
		.lsbr {
			return p.array_init_expr()
		}
		.hash {
			return p.map_init_expr()
		}
		else {
			return p.error_expr('(${@FILE_LINE}) no match for primary expression for Kind.${tok.kind} (${tok.lexeme}).',
				pos: tok.pos()
			)
		}
	}
}

pub fn (mut p Parser) expr(bp token.Precedence) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}

	mut tok := p.cur()

	// Set some state to better be able to guide to map declaration
	if p.prev().kind == .lcbr || tok.kind == .lcbr {
		p.state.is_inside_scope = true
	} else if p.prev().kind == .rcbr || tok.kind == .rcbr {
		p.state.is_inside_scope = false
	}

	prefix_fn := p.prefix_lu[tok.kind] or {
		if p.state.is_inside_scope && p.match(.colon) {
			return p.error_expr('(${@FILE_LINE}) use `#{...}` or `#[Type]Type{}` to declare maps',
				pos: tok.pos()
			)
		}

		return p.error_expr('(${@FILE_LINE}) no (Prefix/NUD) lookup for Kind.${tok.kind} (${tok.lexeme})',
			pos: tok.pos()
		)
	}

	mut left := prefix_fn(mut p)
	tok = p.cur()

	for tok.kind != .eof && int(bp) < int(tok.precedence()) {
		// HACK: for e.g. `assert x == 100\n *ptr = ...` and `assert x\n [1, 2]`, where the token
		// starts a new statement instead of continuing this expression. Same approach V uses :/
		if tok.kind in [.star, .dash, .amp, .lsbr]! && tok.pos().line != p.prev().pos().line {
			return left
		}
		// HACK: a keyword followed by `:` is (could be?) a field key (e.g. `in:`, `type:`) :/
		if tok.kind.is_keyword() && p.peek(1).kind == .colon {
			return left
		}
		infix_fn := p.infix_lu[tok.kind] or { return left }
		left = infix_fn(mut p, left)
		tok = p.cur()
	}

	return left
}

pub fn (mut p Parser) grouping() ast.ExprId {
	return grouping_expr(mut p)
}

// grouping_expr (Prefix/NUD) parses code like `(<expr>)`.
pub fn grouping_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	p.expect(.lpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse start in group expression: ${err.msg()}',
			pos: start_pos
		)
	}
	expr := p.expr(.lowest)
	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end in group expression: ${err.msg()}',
			pos: start_pos
		)
	}
	return p.ast.make_expr(ast.GroupExpr{
		pos:  start_pos
		expr: expr
	})
}

// context_expr (Prefix/NUD) parses the `context` keyword as an expression.
pub fn context_expr(mut p Parser) ast.ExprId {
	start_pos := p.cur().pos()
	p.expect(.key_context) or {
		return p.error_expr('(${@FILE_LINE}) could not parse context expression: ${err.msg()}',
			pos: start_pos
		)
	}
	p.facts.code.has_context = true
	return p.ast.make_expr(ast.ContextExpr{
		pos: start_pos
	})
}

// spawn_expr (Prefix/NUD) parses `spawn <CallExpr>`.
pub fn spawn_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	p.expect(.key_spawn) or {
		return p.error_expr('(${@FILE_LINE}) could not parse `spawn` expression: ${err.msg()}',
			pos: start_pos
		)
	}

	call_id := p.expr(.postfix)
	call := p.ast.expr(call_id)
	if call !is ast.CallExpr {
		return p.error_expr('(${@FILE_LINE}) `spawn` expects a function or method call',
			pos:     start_pos
			details: w.Details{
				text: 'only a call can run on a thread, write `spawn f(...)` or `spawn obj.method(...)`'
			}
		)
	}
	mut spawn_call := call as ast.CallExpr
	if spawn_call.or_block != ast.c_nothing || spawn_call.propagate {
		return p.error_expr('(${@FILE_LINE}) a `spawn`ed call cannot use `or { }` or `!`',
			pos:     start_pos
			details: w.Details{
				text: 'option/result can be handled on the value `.wait()` returns'
			}
		)
	}
	spawn_call.pos = start_pos
	spawn_call.is_spawn = true
	p.facts.code.has_spawn = true
	p.dotted_idents[w.c_async_module] = true // `spawn` implicitly `$import` `async` module
	p.ast.set_expr(call_id, spawn_call)
	return call_id
}

// enum_value_expr (Prefix/NUD) parses `.<ident>` as an enum field shorthand.
pub fn enum_value_expr(mut p Parser) ast.ExprId {
	start_pos := p.cur().pos()
	p.expect(.dot) or {
		return p.error_expr('(${@FILE_LINE}) could not parse enum value expression: ${err.msg()}',
			pos: start_pos
		)
	}
	// NOTE: Allow keywords in enum field names (e.g. `.nil`, `.true`, `.return`)
	if !(p.cur().kind == .ident || p.cur().kind.is_keyword()) {
		return p.error_expr('(${@FILE_LINE}) expected identifier after "." in enum value expression',
			pos: p.cur().pos()
		)
	}
	p.next()
	field_ident := p.peek(-1).lexeme
	p.facts.stats.desugar.enum_value_expr++
	return p.ast.make_expr(ast.EnumValueExpr{
		pos:      start_pos
		ident:    field_ident
		scope_id: p.facts.cur_scope_id()
	})
}

// comptime_const_expr parses `@<namespace>.<ident>` (e.g., `@os.linux`, `@arch.amd64`, `@code.line`).
pub fn comptime_const_expr(mut p Parser) ast.ExprId {
	start_pos := p.cur().pos()
	p.expect(.at) or {
		return p.error_expr('(${@FILE_LINE}) could not parse builtin constant: ${err.msg()}',
			pos: start_pos
		)
	}
	ns_tok := p.cur()
	p.expect(.ident) or {
		return p.error_expr('expected namespace after `@` (e.g., `@os`, `@arch`, `@code`)',
			pos: start_pos
		)
	}
	namespace := ns_tok.lexeme

	p.expect(.dot) or {
		return p.error_expr('expected `.` after `@${namespace}`',
			pos: p.cur().pos()
		)
	}

	ident_tok := p.cur()
	// `fn` is a keyword but we support `@code.fn`
	if ident_tok.kind == .key_fn {
		p.next()
	} else {
		p.expect(.ident) or {
			return p.error_expr('expected identifier after `@${namespace}.`',
				pos: p.cur().pos()
			)
		}
	}
	ident := ident_tok.lexeme

	if p.mode != .fmt && namespace == 'code' && ident == 'fn' {
		fn_name := if p.state.fn_frames.len > 0 {
			p.state.fn_frames.last().name
		} else {
			w.c_main_fn_ident
		}
		return p.ast.make_expr(ast.BasicLitExpr{
			pos:   start_pos.extend(ident_tok.pos())
			kind:  .string
			raw:   fn_name
			value: fn_name
			hints: .const | .compile_time_const
		})
	}

	if p.mode != .fmt {
		p.facts.stats.comptime.const_expr++
	}

	return p.ast.make_expr(ast.CompTimeConstExpr{
		pos:       start_pos.extend(ident_tok.pos())
		namespace: namespace
		ident:     ident
	})
}

pub fn (mut p Parser) ident_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}

	if !p.check(.ident) {
		return p.error_expr('(${@FILE_LINE}) expected ident but got "${p.cur().kind}',
			pos: p.cur().pos()
		)
	}

	tok := p.cur()
	// start_pos := tok.pos()

	ident := tok.lexeme

	// c'...' C string literal
	if ident == 'c' && p.peek(1).kind == .string {
		p.next() // consume the `c` ident, advance to the string token
		return p.cstring_expr()
	}

	if w.is_primitive_type_ident(ident) && p.peek(1).kind == .lpar {
		// Parse primitive type casts like `x :: u32(y)`
		return p.cast_expr()
	}

	ident_expr := ast.IdentExpr{
		pos:      tok.pos()
		value:    ident
		scope_id: p.facts.cur_scope_id()
	}

	if p.is_type_ident(ident) && p.peek(1).kind == .lcbr {
		return p.union_or_struct_init_expr()
	}
	// `List.<int>{...}` polymorphic type parameter
	if p.is_type_ident(ident) && p.peek(1).kind == .dot && p.peek(2).kind == .lt {
		return p.union_or_struct_init_expr()
	}
	// NOTE: `<mod>.<Type>{...}` and `<mod>.<Type>.<int>{...}` module struct init
	if ident in p.facts.all_imports && p.peek(1).kind == .dot && p.peek(2).kind == .ident
		&& w.is_type_ident(p.peek(2).lexeme)
		&& (p.peek(3).kind == .lcbr || (p.peek(3).kind == .dot && p.peek(4).kind == .lt)) {
		return p.union_or_struct_init_expr()
	}
	return p.ast.make_expr(ident_expr)
}

// cast_expr parses `<Type>(<expr>)` (e.g. `i16(x)`, `&void(s)`).
pub fn (mut p Parser) cast_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	type_tok := p.cur()
	start_pos := type_tok.pos()
	target_type := p.type()
	p.expect(.lpar) or {
		return p.error_expr('(${@FILE_LINE}) expected "(" after type "${type_tok.lexeme}" in cast expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	inner := p.expr(.lowest)
	if !p.check(.rpar) {
		return p.error_expr('(${@FILE_LINE}) expected ")" as end of cast expression, got "${p.cur().kind}"',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	return p.ast.make_expr(ast.CastExpr{
		pos:  start_pos.extend(p.cur().pos())
		type: target_type
		expr: inner
	})
}

pub fn (mut p Parser) string_expr() ast.ExprId {
	tok := p.cur()
	if is_raw_string_lexeme(tok.lexeme) {
		return p.raw_string_expr()
	}
	mut delim := ''
	if dlm := tok.lexeme[0] {
		delim = dlm.ascii_str()
	}
	mut marker_alloc := ast.ExprId(ast.c_nothing) // `'${...}'@<marker>`
	mut is_comptime := false
	mut is_temp := false
	mut is_error := false
	mut has_marker := false
	if p.at_string_marker(tok) {
		marker_alloc, is_temp, is_error, is_comptime = p.string_at_marker() or {
			return p.error_expr(err.msg(),
				pos: p.cur().pos()
			)
		}
		has_marker = true
	}
	if values, raws, exprs, fmts, starts := parse_string_interpolation(tok.lexeme) {
		mut expr_ids := []ast.ExprId{cap: exprs.len}
		for i, src in exprs {
			expr_ids << p.parse_inter_source(src, tok.pos(), tok.pos().index + starts[i])
		}
		p.facts.stats.desugar.string_inter_expr++
		return p.ast.make_expr(ast.StringInterLitExpr{
			pos:         tok.pos()
			delim:       delim
			scope_id:    p.facts.cur_scope_id()
			values:      values
			raws:        if p.mode == .fmt { raws } else { []string{} }
			expr_ids:    expr_ids
			fmts:        fmts
			at_expr:     marker_alloc
			is_comptime: is_comptime
			is_temp:     is_temp
			is_error:    is_error
		})
	}
	if has_marker {
		// NOTE: `<literal string>@...` is interpolation with no parts in which case W the string literal will be
		// cloned *by* allocator e.g. `'abc'@(a)` copies 'abc' into `a`, `'abc'@comptime` resolves to the literal (i.e. nothing happens)
		p.facts.stats.desugar.string_inter_expr++
		return p.ast.make_expr(ast.StringInterLitExpr{
			pos:         tok.pos()
			delim:       delim
			scope_id:    p.facts.cur_scope_id()
			values:      [parse_string_expr_value(tok.lexeme)]
			raws:        if p.mode == .fmt { [p.literal_raw(tok.lexeme)] } else { []string{} }
			at_expr:     marker_alloc
			is_comptime: is_comptime
			is_temp:     is_temp
			is_error:    is_error
		})
	}
	return p.ast.make_expr(ast.BasicLitExpr{
		pos:   tok.pos()
		kind:  .string
		delim: delim
		raw:   p.literal_raw(tok.lexeme)
		value: parse_string_expr_value(tok.lexeme)
		hints: .const | .compile_time_const
	})
}

// raw_string_expr parses a raw string literal `r'...'`.
fn (mut p Parser) raw_string_expr() ast.ExprId {
	tok := p.cur()
	if p.at_string_marker(tok) {
		return p.error_expr('(${@FILE_LINE}) a raw string literal takes no `@` marker',
			pos: tok.pos()
		)
	}
	return p.ast.make_expr(ast.BasicLitExpr{
		pos:    tok.pos()
		kind:   .string
		delim:  tok.lexeme[1].ascii_str()
		value:  parse_string_expr_value(tok.lexeme)
		is_raw: true
		hints:  .const | .compile_time_const
	})
}

// at_string_marker returns `true` when `tok` is directly followed by a postfix `@`.
// NOTE: `@` must be adjacent (no space) and on the same source line as the string literal :/ FFS language design is hard...
fn (p &Parser) at_string_marker(tok token.Token) bool {
	at := p.peek(1)
	tp := tok.pos()
	return at.kind == .at && at.pos().line == tp.line && at.pos().index == tp.index + tok.lexeme.len
}

// string_at_marker parses postfix `@(<allocator>)`, `@temp`, `@error` or `@comptime`.
// string_at_marker returns the allocator expression and a `bool` for which was written (`@temp`/`@error`/`@comptime`).
fn (mut p Parser) string_at_marker() !(ast.ExprId, bool, bool, bool) {
	p.next() // now on `@`
	at := p.cur()
	nxt := p.peek(1)
	if nxt.pos().line != at.pos().line || nxt.pos().index != at.pos().index + 1 {
		return error('(${@FILE_LINE}) expected a marker directly after `@`, valid markers are ${c_string_at_markers}')
	}
	if nxt.kind == .lpar {
		p.next() // now on `(`
		p.next() // now on the first allocator expression token
		alloc_id := p.expr(.lowest)
		if !p.check(.rpar) {
			return error('(${@FILE_LINE}) expected ")" as end of `@(<allocator>)` string literal marker, got "${p.cur().kind}"')
		}
		return alloc_id, false, false, false
	}
	if nxt.kind == .ident && nxt.lexeme == 'temp' {
		p.next()
		// sugar for `@(context.temp_allocator)`
		return p.context_allocator_expr(w.c_temp_allocator_field, nxt.pos()), true, false, false
	}
	if nxt.kind == .ident && nxt.lexeme == 'error' {
		p.next()
		// sugar for `@(context.error_allocator)`
		return p.context_allocator_expr(w.c_error_allocator_field, nxt.pos()), false, true, false
	}
	if nxt.kind == .ident && nxt.lexeme == 'comptime' {
		p.next()
		return ast.ExprId(ast.c_nothing), false, false, true
	}
	return error('(${@FILE_LINE}) unknown string literal marker `@${nxt.lexeme}`, valid markers are ${c_string_at_markers}')
}

// context_allocator_expr returns a `context.<field>` member expression.
fn (mut p Parser) context_allocator_expr(field string, pos w.Pos) ast.ExprId {
	p.facts.code.has_context = true
	ctx := p.ast.make_expr(ast.ContextExpr{})
	return p.ast.make_expr(ast.MemberExpr{
		pos:      pos
		left:     ctx
		ident:    field
		scope_id: p.facts.cur_scope_id()
	})
}

// literal_raw returns the "raw", as wriiten, source of `lexeme`
fn (p &Parser) literal_raw(lexeme string) string {
	if p.mode != .fmt || lexeme.len < 2 {
		return ''
	}
	return lexeme.substr(1, lexeme.len - 1)
}

// parse_inter_source parses `${...}`. `source` starts at `index` in the input.
fn (mut p Parser) parse_inter_source(source string, pos w.Pos, index int) ast.ExprId {
	input := w.Input{
		source: source
		type:   .code
	}
	input_u8 := input.to(.buffer_u8) or {
		return p.error_expr('(${@FILE_LINE}) interpolation: cannot read `${source}`: ${err.msg()}',
			pos: pos
		)
	}
	mut l := lexer.make(wtrace: p.config.wtrace, input_id: pos.input_id, buffer: input_u8.buffer_u8)
	sub_tokens := l.lex_all()
	defer { unsafe { sub_tokens.free() } }
	if l.errors.len > 0 {
		return p.error_expr('(${@FILE_LINE}) interpolation: cannot lex `${source}`', pos: pos)
	}

	mut tokens := []token.Token{cap: sub_tokens.len}
	for t in sub_tokens {
		tokens << token.make(t.kind, t.lexeme, w.Pos{ ...pos, index: index + t.pos().index })
	}
	defer { unsafe { tokens.free() } }
	old_tokens := p.tokens
	old_index := p.index
	p.tokens = tokens
	p.index = -1
	p.next()
	expr_id := p.expr(.lowest)
	trailing := p.cur().kind
	p.tokens = old_tokens
	p.index = old_index
	if trailing != .eof {
		return p.error_expr('(${@FILE_LINE}) interpolation `${source}` unexpected `${trailing}` token, expected .eof',
			pos: pos
		)
	}
	return expr_id
}

pub fn (mut p Parser) cstring_expr() ast.ExprId {
	tok := p.cur()
	mut delim := ''
	if dlm := tok.lexeme[0] {
		delim = dlm.ascii_str()
	}
	return p.ast.make_expr(ast.BasicLitExpr{
		pos:   tok.pos()
		kind:  .cstring
		delim: delim
		raw:   p.literal_raw(tok.lexeme)
		value: parse_string_expr_value(tok.lexeme)
		hints: .const | .compile_time_const
	})
}

// infix_expr parses code like `<left expr> <operator> <right expr>`. For example: `a + b`.
// An "infix expression" is also known as "binary expression" and LED/Left Denotation/led
pub fn infix_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok_operator := p.cur()
	p.next()
	right := p.expr(tok_operator.precedence())
	if tok_operator.kind in [.key_in, .not_in]! {
		p.facts.stats.desugar.in_expr++
	}
	return p.ast.make_expr(ast.InfixExpr{
		pos:      tok_operator.pos()
		left:     left
		operator: tok_operator
		right:    right
	})
}

// if_prefix_expr parses `if` in expression position (e.g. `x :: if cond { 1 } else { 2 }`)
pub fn if_prefix_expr(mut p Parser) ast.ExprId {
	return p.if_expr(true)
}

// match_prefix_expr parses `match` in expression position (e.g. `x :: match v { ... }`)
pub fn match_prefix_expr(mut p Parser) ast.ExprId {
	return p.match_expr(true)
}

// prefix_expr parses code like `-<expr>` where `-` is the prefix.
// An "prefix expression" is also known as NUD/Null Denotation/nud.
pub fn prefix_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok_operator := p.cur()

	if tok_operator.kind == .not {
		prev := p.prev_token_skip_comments()
		// `$if` lexes `if` as an ident
		if prev.kind in c_value_end_kinds && prev.pos().line == tok_operator.pos().line
			&& !(prev.kind == .ident && prev.lexeme == 'if') {
			return p.error_expr('`!` is used for calls that returns a result (`!T`)',
				pos: tok_operator.pos()
			)
		}
	}

	if tok_operator.kind == .amp {
		// NOTE: The special case `&<Type>(<expr>)` (a reference cast, not address-of).
		mut depth := i8(1)
		for p.peek(depth).kind == .amp {
			depth++
			if depth == 255 {
				return p.error_expr('(${@FILE_LINE}) too many reference characters `&`. Use fewer `&` in `&&&&&<Type>`',
					pos: tok_operator.pos().with_len(depth)
				)
			}
		}
		type_tok := p.peek(depth)
		after := p.peek(depth + 1)
		if after.kind == .lpar && type_tok.kind == .ident
			&& (w.is_primitive_type_ident(type_tok.lexeme) || w.is_type_ident(type_tok.lexeme)) {
			result := p.cast_expr()
			p.next() // eat `)`
			return result
		}
		// Oooof... module cast: `&<module>.<Type>(<expr>)`
		member_tok := p.peek(depth + 2)
		if after.kind == .dot && type_tok.kind == .ident && !w.is_type_ident(type_tok.lexeme)
			&& member_tok.kind == .ident && w.is_type_ident(member_tok.lexeme)
			&& p.peek(depth + 3).kind == .lpar {
			result := p.cast_expr()
			p.next() // eat `)`
			return result
		}
	}
	p.next()
	right := p.expr(.prefix)
	if tok_operator.kind == .amp && !p.state.in_field_default
		&& p.ast.expr(right) is ast.UnionOrStructInitExpr {
		p.facts.stats.desugar.heap_init_expr++
	}
	return p.ast.make_expr(ast.PrefixExpr{
		pos:      tok_operator.pos()
		operator: tok_operator
		right:    right
	})
}

// assignment_expr (Infix/LED)
pub fn assignment_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok_operator := p.cur()

	// De-sugar `<left>++` to `<left> = <left> + 1`
	if tok_operator.kind == .plus_plus {
		p.next()
		one := p.ast.make_expr(number_expr('', token.make(.number, '1', tok_operator.pos())))
		infix := p.ast.make_expr(ast.InfixExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.plus, '+', tok_operator.pos())
			right:    one
		})
		return p.ast.make_expr(ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.assign, '=', tok_operator.pos())
			right:    infix
			src_op:   tok_operator
		})
	} else if tok_operator.kind == .dash_dash {
		// De-sugar `<left>--` to `<left> = <left> - 1`
		p.next()
		one := p.ast.make_expr(number_expr('', token.make(.number, '1', tok_operator.pos())))
		infix := p.ast.make_expr(ast.InfixExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.dash, '-', tok_operator.pos())
			right:    one
		})
		return p.ast.make_expr(ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.assign, '=', tok_operator.pos())
			right:    infix
			src_op:   tok_operator
		})
	}
	p.next()
	right := p.expr(tok_operator.precedence())

	// Map compound assignment operator to its binary operator for de-sugaring.
	// `<left> X= <right>` -> `<left> = <left> X <right>`
	binary_op := match tok_operator.kind {
		.assign { token.Kind.assign }
		.plus_assign { token.Kind.plus }
		.dash_assign { token.Kind.dash }
		.star_assign { token.Kind.star }
		.slash_assign { token.Kind.slash }
		.mod_assign { token.Kind.mod }
		.and_assign { token.Kind.amp }
		.or_assign { token.Kind.pipe }
		.xor_assign { token.Kind.xor }
		.left_shift_assign { token.Kind.left_shift }
		.right_shift_assign { token.Kind.right_shift }
		.unsigned_right_shift_assign { token.Kind.unsigned_right_shift }
		.boolean_and_assign { token.Kind.and }
		.boolean_or_assign { token.Kind.or }
		else { panic('(${@FILE_LINE}) unhandled compound assignment operator: ${tok_operator.kind}') }
	}

	if binary_op == .assign {
		return p.ast.make_expr(ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: tok_operator
			right:    right
			src_op:   tok_operator
		})
	}

	// De-sugar `<left> <op>= <right>` to `<left> = <left> <op> <right>`
	infix := p.ast.make_expr(ast.InfixExpr{
		pos:      tok_operator.pos()
		left:     left
		operator: token.make(binary_op, tok_operator.lexeme.trim_right('='), tok_operator.pos())
		right:    right
	})
	return p.ast.make_expr(ast.AssignExpr{
		pos:      tok_operator.pos()
		left:     left
		operator: token.make(.assign, '=', tok_operator.pos())
		right:    infix
		src_op:   tok_operator
	})
}

pub fn call_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	start_pos := tok.pos()

	// NOTE: no "p.expect(.lpar) or { ... }" here since the caller (primary_expr) does a p.next()...
	if tok.kind != .lpar {
		return p.error_expr('(${@FILE_LINE}) could not parse call expression. Expected "(", but got "${tok.lexeme}"',
			pos: start_pos
		)
	}

	mut expr := left
	for !p.done() {
		if p.match(.lpar) {
			expr = finish_call(mut p, start_pos, expr)
		} else {
			break
		}
	}

	return expr
}

fn finish_call(mut p Parser, start_pos w.Pos, callee ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	mut arguments := []ast.ExprId{}
	mut kv_fields := []ast.KeyValueExpr{}
	mut kv_mode := false
	mut kv_start_pos := tok.pos()

	p.state.decl_stack << DeclData{
		hints: .const | .compile_time_const
	}
	defer { p.state.decl_stack.pop() }

	if tok.kind != .rpar {
		for !p.done() {
			cur := p.cur()
			// Trailing struct params ("named arguments") `x(<ident>: <expr>, ...)` (incl. keywords `alias:`)
			if (cur.kind == .ident || cur.kind.is_keyword()) && p.peek(1).kind == .colon {
				if !kv_mode {
					kv_start_pos = cur.pos()
					kv_mode = true
				}
				key_tok := cur
				key_expr := p.ast.make_expr(ast.IdentExpr{
					pos:      key_tok.pos()
					value:    key_tok.lexeme
					scope_id: p.facts.cur_scope_id()
				})
				p.next() // consume ident
				p.expect(.colon) or {
					return p.error_expr('(${@FILE_LINE}) expected ":" after named argument key: ${err.msg()}',
						pos: p.cur().pos()
					)
				}
				value_expr := p.expr(.lowest)
				kv_fields << ast.KeyValueExpr{
					key:   key_expr
					value: value_expr
				}
			} else {
				if kv_mode {
					return p.error_expr('(${@FILE_LINE}) positional argument(s) after named argument(s) is not allowed',
						pos: cur.pos()
					)
				}
				arguments << p.expr(.lowest)
			}
			if p.match(.comma) {
				continue
			}
			// entries may omit comma (like struct init fields)
			if kv_mode && p.cur().kind == .ident && p.peek(1).kind == .colon {
				continue
			}
			break
		}
	}

	if kv_mode {
		if kv_fields.len > w.c_max_fn_parameters {
			return p.error_expr('(${@FILE_LINE}) named argument list of call is longer than the allowed ${w.c_max_fn_parameters}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		arguments << p.ast.make_expr(ast.UnionOrStructInitExpr{
			pos:             kv_start_pos
			type_ident:      w.c_deferred_struct_type_ident
			fields:          kv_fields
			origin_scope_id: p.facts.cur_scope_id()
		})
	}

	if arguments.len > w.c_max_fn_parameters {
		return p.error_expr('(${@FILE_LINE}) argument list of call is longer than the allowed ${w.c_max_fn_parameters}',
			pos: start_pos.extend(p.cur().pos())
		)
	}

	// paren :=
	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of call expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	// `or { }` block
	mut or_block := ast.StmtId(ast.c_nothing)
	mut propagate := false
	if p.cur().kind == .key_or {
		p.next() // consume `or`
		or_block = p.block_stmt()
	} else if p.cur().kind in [.not, .question]! {
		p.next() // consume `!` / `?`
		propagate = true
	}

	return p.ast.make_expr(ast.CallExpr{
		pos:       start_pos
		callee:    callee
		args:      arguments
		scope_id:  p.facts.cur_scope_id()
		or_block:  or_block
		propagate: propagate
	})
}

// index_expr parses code like `<left expr>[<index expr>]`
pub fn index_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	tok := p.cur()
	start_pos := tok.pos()

	p.expect(.lsbr) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of index access expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	if tok.kind != .lsbr {
		return p.error_expr('(${@FILE_LINE}) could not parse index access expression.',
			pos: start_pos
		)
	}

	mut idx_expr := p.expr(.lowest)

	p.expect(.rsbr) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of index access expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	// `or { }` block
	mut or_block := ast.StmtId(ast.c_nothing)
	if p.cur().kind == .key_or {
		p.next() // consume `or`
		or_block = p.block_stmt()
		p.facts.stats.desugar.index_or_expr++
	}

	return p.ast.make_expr(ast.IndexExpr{
		pos:      start_pos
		left:     left
		index:    idx_expr
		or_block: or_block
	})
}

// fn_expr parses code like `fn <(r Receiver)> <ident>(<parameter,>?) <{block stmt}>`
pub fn (mut p Parser) fn_expr() ast.ExprId {
	return fn_expr(mut p)
}

// is_cur_module_type returns `mod.Type` if cur token (after `&`) is considered a module type, or `''`.
fn (p &Parser) is_cur_module_type() string {
	mut n := i8(0)
	for p.peek(n).kind == .amp {
		n++
	}
	mod_tok := p.peek(n)
	type_tok := p.peek(n + 2)
	if mod_tok.kind == .ident && p.peek(n + 1).kind == .dot && type_tok.kind == .ident
		&& w.is_type_ident(type_tok.lexeme) {
		return '${mod_tok.lexeme}.${type_tok.lexeme}'
	}
	return ''
}

// fn_expr_starts_method_receiver returns `true` if the parser is at the start of a method receiver,
//
// NOTE: Disambiguates `fn (a int) ...` (method on int) from anonymous fns like `fn (a int) int { ... }` or `fn (a int) { ... }`
// a method *must* be followed by `<method_name>(` after ending `)`.
fn (mut p Parser) fn_expr_starts_method_receiver() bool {
	if p.cur().kind != .lpar {
		return false
	}
	// `) <ident> (` is unique to a method declaration.
	recv_ident, ri := p.peek_over(1, p.index)
	if recv_ident.kind != .ident {
		return false
	}
	_, mut idx, ok := p.scan_receiver_type(ri)
	if !ok {
		return false
	}
	mut tok := token.Token{}
	tok, idx = p.peek_over(1, idx)
	if tok.kind != .rpar {
		return false
	}
	tok, idx = p.peek_over(1, idx)
	// NOTE: keywords are valid method names (e.g. `match`), except `fn`...
	// Comparison operators are valid method names (`fn (a &Foo) == (b &Foo) bool`).
	if tok.kind != .ident && !tok.kind.is_cmp_operator() && !tok.kind.is_arith_operator()
		&& !(tok.kind.is_keyword() && tok.kind != .key_fn) {
		return false
	}
	tok, _ = p.peek_over(1, idx)
	return tok.kind == .lpar
}

fn (p &Parser) scan_receiver_type(idx int) (token.Token, int, bool) {
	mut tok, mut i := p.peek_over(1, idx)
	for tok.kind == .amp {
		tok, i = p.peek_over(1, i)
	}
	if tok.kind == .dollar {
		// `$T` polymorphic receiver
		tok, i = p.peek_over(1, i)
		return tok, i, tok.kind == .ident
	}
	if tok.kind == .hash {
		// Map `#[K]V`: skip `#`, scan the `[K]` brackets then the value type
		tok, i = p.peek_over(1, i) // `#` -> `[`
		if tok.kind != .lsbr {
			return token.eof(), i, false
		}
		mut depth := 1
		for depth > 0 {
			tok, i = p.peek_over(1, i)
			match tok.kind {
				.lsbr { depth++ }
				.rsbr { depth-- }
				.eof { return token.eof(), i, false }
				else {}
			}
		}
		return p.scan_receiver_type(i)
	} else if tok.kind == .lsbr {
		// Array `[]T` / fixed `[N]T` scan to the matching `]` then the element type
		mut depth := 1
		for depth > 0 {
			tok, i = p.peek_over(1, i)
			match tok.kind {
				.lsbr { depth++ }
				.rsbr { depth-- }
				.eof { return token.eof(), i, false }
				else {}
			}
		}
		return p.scan_receiver_type(i)
	}
	// single-token base type (primitive/struct ident), optionally followed by `.<...>` type arguments
	after_tok, after_i := p.peek_over(1, i)
	if after_tok.kind == .dot {
		mod_type_tok, mod_type_i := p.peek_over(1, after_i)
		if mod_type_tok.kind == .ident {
			// `mod.Type` type of *another* module
			return mod_type_tok, mod_type_i, true
		}
		lt_tok, lt_i := p.peek_over(1, after_i)
		if lt_tok.kind == .lt {
			mut depth := 1
			mut j := lt_i
			for depth > 0 {
				mut ct := token.Token{}
				ct, j = p.peek_over(1, j)
				match ct.kind {
					.lt { depth++ }
					.gt { depth-- }
					.right_shift { depth -= 2 }
					.eof { return token.eof(), j, false }
					else {}
				}
			}
			return tok, j, true
		}
	}
	return tok, i, true
}

// fn_expr parses code like `fn <(r Receiver)> <ident>(<parameter,>?) <{block stmt}>`
pub fn fn_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	fn_token_index := p.index
	p.expect(.key_fn) or {
		return p.error_expr('(${@FILE_LINE}) error parsing start of function declaration statement ${err.msg()}',
			pos: start_pos
		)
	}
	scope_def_id := p.facts.cur_scope_id()

	// NOTE: for checking `$returned` placement
	saved_in_defer := p.state.in_defer
	p.state.in_defer = false
	defer {
		p.state.in_defer = saved_in_defer
	}

	mut captures := []string{}
	mut is_method := false
	mut receiver_ident := token.make(.error, '', start_pos)
	mut receiver_type := types.Type(types.Err{
		value: w.WError{
			area: .parser
			pos:  start_pos
		}
	})
	if p.fn_expr_starts_method_receiver() {
		p.expect(.lpar) or {
			return p.error_expr('(${@FILE_LINE}) error parsing start of receiver for method declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		// receiver for method
		receiver_ident = p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) error parsing receiver ident of method declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		receiver_type_start := p.cur().pos()
		receiver_module_type := p.is_cur_module_type()
		receiver_type = p.type()
		if receiver_module_type != '' {
			p.errors << p.make_w_error('a method can not be declared on `${receiver_module_type}`, a type of the module `${receiver_module_type.all_before('.')}`',
				pos: receiver_type_start.extend(p.prev_token_skip_comments().pos())
			)
		}
		if receiver_type.is_ref() && receiver_type is types.Array {
			return p.error_expr('method receiver cannot be `&[]Type`. Arrays are always passed by reference, use `[]Type` instead',
				pos: receiver_type_start
			)
		}
		if receiver_type.is_ref() && receiver_type is types.Map {
			return p.error_expr('method receiver cannot be `&#[K]V`. Maps are always passed by reference, use `#[K]V` instead',
				pos: receiver_type_start
			)
		}
		p.expect(.rpar) or {
			return p.error_expr('(${@FILE_LINE}) no ")" found at end of method declaration statement ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		is_method = true
	} else {
		// Captured variables
		if p.match(.lsbr) {
			for !p.done() {
				capture_ident := p.cur()
				p.expect(.ident) or {
					return p.error_expr('(${@FILE_LINE}) no identifier found in capture list for function declaration statement ${err.msg()}',
						pos: p.cur().pos()
					)
				}
				captures << capture_ident.lexeme
				if p.match(.comma) {
					continue
				}
				break
			}
			p.expect(.rsbr) or {
				return p.error_expr('(${@FILE_LINE}) no "]" found at end of capture list for function declaration statement ${err.msg()}',
					pos: p.cur().pos()
				)
			}
		}
	}

	if is_method && p.cur().kind.is_arith_operator() && p.peek(1).kind == .lpar {
		return p.error_expr('operator method `${p.cur().lexeme}` is not supported, only comparison operators (`==`, `!=`, `<`, `<=`, `>`, `>=`) can be method names',
			pos: p.cur().pos()
		)
	}

	if p.state.decl_stack.len == 0 {
		// NOTE: This accounts for when parsing inline anonymous functions like:
		// `thrice(fn (a int) { println(a) })`
		p.state.decl_stack << DeclData{
			hints: .const | .compile_time_const
		}
		// Pop them again after parsing for a sanitized stack
		defer(fn) { p.state.decl_stack.pop() }
	}

	mut decl_data := p.state.decl_stack.pop()
	mut is_anonymous := false
	// Guarantees an ident for *all* functions
	ident := if p.match(.ident) {
		p.peek(-1).lexeme
	} else if is_method && p.cur().kind.is_keyword() && p.peek(1).kind == .lpar {
		// NOTE: allow keyword as method name (e.g. `match`)
		name := p.cur().lexeme
		p.next() // consume keyword
		name
	} else if is_method && p.cur().kind.is_cmp_operator() && p.peek(1).kind == .lpar {
		name := p.cur().lexeme
		p.next() // consume operator
		name
	} else {
		is_anonymous = true
		if decl_data.ident == '' || decl_data.ident == scope_def_id.all_after_last('.')
			|| decl_data.value_token_index != fn_token_index {
			p.state.anonymous++
			'anon_${p.state.anonymous}'
		} else {
			decl_data.ident
		}
	}
	outer_ident := decl_data.ident
	decl_data.ident = ident
	p.state.decl_stack << decl_data
	if is_anonymous {
		defer(fn) {
			if p.state.decl_stack.len > 0 {
				mut top := p.state.decl_stack.pop()
				top.ident = outer_ident
				p.state.decl_stack << top
			}
		}
	}

	// `fn f.<$T>(...)`
	poly_params := if !is_anonymous { p.parse_poly_param_decls() } else { []ast.PolyParamDecl{} }

	if captures.len > w.c_max_closure_captures {
		return p.error_expr('(${@FILE_LINE}) capture list of "${ident}" is longer than the allowed ${w.c_max_closure_captures}',
			pos: start_pos.extend(p.cur().pos())
		)
	}

	p.expect(.lpar) or {
		return p.error_expr('(${@FILE_LINE}) no "(" found in function "${ident}" declaration statement ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	mut parameters := []ast.FnParameter{}

	if is_method {
		parameters << ast.FnParameter{
			pos:   receiver_ident.pos()
			ident: receiver_ident.lexeme
			type:  receiver_type
		}
	}

	mut seen_variadic := false
	for !p.done() && p.cur().kind != .rpar {
		param_ident := p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) no identifier found in function "${ident}" parameters declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		// `<ident> ...<type>` variadic parameter
		is_variadic := p.match(.ellipsis)
		if is_variadic && seen_variadic {
			return p.error_expr('(${@FILE_LINE}) function "${ident}" cannot declare more than one variadic parameter',
				pos: param_ident.pos()
			)
		}
		seen_variadic = seen_variadic || is_variadic

		type := p.type()
		// NOTE: Quirk: a variadic param is "seen" in the body as an array of the element type.
		// The CAT (`bind_variadic_call`) passes a fixed-size array per call site for the actual argument, to avoid heap allocations...
		param_type := if is_variadic {
			types.Type(types.Array{
				value_type: type
			})
		} else {
			type
		}
		parameter := ast.FnParameter{
			pos:         param_ident.pos()
			ident:       param_ident.lexeme
			type:        param_type
			is_variadic: is_variadic
		}

		parameters << parameter
		if p.match(.comma) {
			continue
		}
		break
	}

	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of "${ident}" call expression ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	mut return_type := ?types.Type(none)
	if p.cur().kind == .not {
		// `!T` result return type (or `!` when no value type follows).
		p.next()
		inner := if p.cur().kind in c_value_type_start_kinds || p.at_poly_param() {
			p.type()
		} else {
			types.c_type_void
		}
		return_type = types.Type(types.ResultType{
			value_type: inner
		})
	} else if p.cur().kind == .question {
		// `?T` option return type (or `?` when no value type follows).
		p.next()
		inner := if p.cur().kind in c_value_type_start_kinds || p.at_poly_param() {
			p.type()
		} else {
			types.c_type_void
		}
		return_type = types.Type(types.OptionType{
			value_type: inner
		})
	} else if p.cur().kind in c_value_type_start_kinds || p.at_poly_param() {
		return_type = p.type()
	}

	p.facts.scope_enter(ast.Expr(ast.FnExpr{
		ident:     ident
		is_method: is_method
		params:    parameters
	}))
	defer {
		p.facts.scope_leave(ast.Expr(ast.FnExpr{
			ident:     ident
			is_method: is_method
			params:    parameters
		}))
	}

	// `$modify { ... }` block between fn signature and fn body (NOTE: polymorphic fns ONLY)
	mut modify_body := ast.StmtId(ast.c_nothing)
	if p.at_combined_ident(.dollar, 'modify') {
		p.next() // consume `$`
		p.next() // consume `modify`
		modify_body = p.block_stmt()
	}

	// Check for trailing `$foreign <ident>`.
	is_foreign := p.at_combined_ident(.dollar, w.c_comptime_foreign_ident)

	// If `$foreign` no body `{ ... }` follows.
	if is_foreign {
		p.expect(.dollar) or {
			return p.error_expr('(${@FILE_LINE}) error parsing `\$foreign` declaration: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) error parsing `\$foreign` declaration identifier: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		lib_tok := p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) expected library identifier after `\$foreign`: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		foreign_lib := lib_tok.lexeme

		mut foreign_symbol := ''
		if p.cur().kind == .string {
			// The optional `<symbol>` in `$foreign <lib> '<symbol>'`
			sym_tok := p.cur()
			sym_pos := sym_tok.pos()
			p.expect(.string) or {
				return p.error_expr('(${@FILE_LINE}) error parsing `\$foreign` symbol literal: ${err.msg()}',
					pos: p.cur().pos()
				)
			}
			foreign_symbol = parse_string_expr_value(sym_tok.lexeme)
			if foreign_symbol == ident {
				return p.error_expr('(${@FILE_LINE}) `\$foreign` symbol "${foreign_symbol}" and function name "${ident}" are the same. Use just `\$foreign ${foreign_lib}`',
					pos: sym_pos
				)
			}
		}

		foreign_body := p.ast.make_stmt(ast.BlockStmt{
			pos:       p.cur().pos()
			is_scoped: false
			scope_id:  '${w.c_unused_scope_id} (foreign body)'
		})
		return p.ast.make_expr(ast.FnExpr{
			pos:          start_pos
			ident:        ident
			scope_id:     scope_def_id
			is_method:    is_method
			is_anonymous: is_anonymous
			captures:     captures
			params:       parameters
			body:         foreign_body
			return_type:  types.opt_type(return_type)
			foreign:      ast.opt_foreign(ast.Foreign{
				lib:    foreign_lib
				symbol: foreign_symbol
			})
		})
	}

	if p.mode != .fmt {
		p.fn_enter(ident, is_method || is_anonymous, parameters.len, return_type, start_pos)
	}
	body := p.block_stmt(is_scoped: false)
	if p.mode != .fmt {
		p.state.fn_frames.pop()
	}
	body_stmt := p.ast.stmt(body)
	if body_stmt is ast.ErrorStmt {
		return p.ast.make_expr(ast.ErrorExpr{
			pos:   body_stmt.pos
			value: body_stmt.value
		})
	}

	return p.ast.make_expr(ast.FnExpr{
		pos:          start_pos
		ident:        ident
		scope_id:     scope_def_id
		is_method:    is_method
		is_anonymous: is_anonymous
		captures:     captures
		params:       parameters
		body:         body
		return_type:  types.opt_type(return_type)
		modify_body:  modify_body
		poly_params:  poly_params
	})
}

// member_expr parses code like `<left>.<ident>`.
pub fn member_expr(mut p Parser, left ast.ExprId) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	start_pos := tok.pos()

	p.expect(.dot) or {
		return p.error_expr('(${@FILE_LINE}) could not parse member access expression: ${err.msg()}',
			pos: start_pos
		)
	}
	// `.<T, ...>(...)` explicit type arguments for a polymorphic call
	if p.cur().kind == .lt {
		return p.finish_poly_args_call(start_pos, left)
	}
	// `.$(<expr>)` comptime dynamic member access (e.g. `x.$(f.name)`)
	if p.cur().kind == .dollar && p.peek(1).kind == .lpar {
		p.next() // consume `$`
		p.next() // consume `(`
		dyn_ident := p.expr(.lowest)
		p.expect(.rpar) or {
			return p.error_expr('(${@FILE_LINE}) could not parse end of dynamic member access `.\$(<expr>)`: ${err.msg()}',
				pos: start_pos
			)
		}
		p.facts.stats.comptime.dyn_member_expr++
		return p.ast.make_expr(ast.MemberExpr{
			pos:       start_pos
			left:      left
			dyn_ident: dyn_ident
			scope_id:  p.facts.cur_scope_id()
		})
	}
	// `.@<ident>` member access (e.g. `context.@allocator`)
	is_at := p.cur().kind == .at && p.peek(1).kind == .ident
	if is_at {
		p.next() // consume `@`
	}
	ident := p.cur()
	// NOTE: Allow keywords in enum field names (e.g. `.nil`, `.true`, `.return`)
	if !(ident.kind == .ident || ident.kind.is_keyword()) {
		return p.error_expr('(${@FILE_LINE}) could not parse identifier of member access expression: expected ".ident" got ".${ident.kind}"',
			pos: ident.pos()
		)
	}
	p.next()

	mut left_expr := p.ast.expr(left)
	for left_expr is ast.GroupExpr {
		left_expr = p.ast.expr((left_expr as ast.GroupExpr).expr)
	}
	if left_expr is ast.IdentExpr {
		p.dotted_idents[(left_expr as ast.IdentExpr).value] = true
	}

	member_expr := ast.MemberExpr{
		pos:      start_pos
		ident:    if is_at { '@${ident.lexeme}' } else { ident.lexeme }
		left:     left
		scope_id: p.facts.cur_scope_id()
	}
	return p.ast.make_expr(member_expr)
}

// finish_poly_args_call parses `<callee>.<T, ...>(<args>)` explicit type arguments for a polymorphic function call (e.g. `mem.new.<int>()`).
fn (mut p Parser) finish_poly_args_call(start_pos w.Pos, callee ast.ExprId) ast.ExprId {
	poly_args := p.parse_poly_arg_list()
	p.expect(.lpar) or {
		return p.error_expr('(${@FILE_LINE}) expected "(" after `.<...>` type argument list (only calls take explicit type arguments): ${err.msg()}',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	call_id := finish_call(mut p, start_pos, callee)
	call := p.ast.expr(call_id)
	if call is ast.CallExpr {
		mut ce := call
		ce.poly_args = poly_args
		p.ast.set_expr(call_id, ce)
	}
	return call_id
}

// union_or_struct_init_expr parses `<ident>{ f1: <expr>, f2: ... }` or `<mod>.<ident>{ ... }`.
pub fn (mut p Parser) union_or_struct_init_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	mut tok := p.cur()
	start_pos := tok.pos()

	mut origin_scope_id := if p.mode == .fmt { '' } else { p.facts.cur_scope_id() }
	if tok.kind == .ident && tok.lexeme in p.facts.all_imports && p.peek(1).kind == .dot
		&& p.peek(2).kind == .ident && w.is_type_ident(p.peek(2).lexeme) {
		mod_ident := tok.lexeme
		p.dotted_idents[mod_ident] = true
		origin_scope_id = p.module_qualified_scope_id(mod_ident)
		p.next() // consume `<mod>`
		p.next() // consume `.`
		tok = p.cur()
	}
	ident := tok

	p.expect(.ident) or {
		return p.error_expr('(${@FILE_LINE}) could not parse init expression: ${err.msg()}',
			pos: start_pos
		)
	}
	if !p.is_type_ident(ident.lexeme) {
		return p.error_expr('(${@FILE_LINE}) expected a type identifier in init expression',
			pos: start_pos
		)
	}

	// `.<T, ...>` polymorphic type arguments (e.g. `List.<int>{...}`)
	poly_args := p.parse_opt_poly_args()

	mut fields := []ast.KeyValueExpr{}

	// {...}
	if p.match(.lcbr) {
		tok = p.cur()
		for !p.done() && tok.kind != .rcbr {
			// `...<expr>` spread operator (e.g. `St{...st1, f: v}`). (NOTE: stored as a `...` keyed field!)
			if p.cur().kind == .ellipsis {
				ellipsis_tok := p.cur()
				if fields.len != 0 {
					return p.error_expr('(${@FILE_LINE}) `...` spread must be the first entry in an init expression',
						pos: ellipsis_tok.pos()
					)
				}
				p.next() // consume `...`
				fields << ast.KeyValueExpr{
					key:   p.ast.make_expr(ast.IdentExpr{
						pos:      ellipsis_tok.pos()
						value:    w.c_spread_init_key
						scope_id: p.facts.cur_scope_id()
					})
					value: p.expr(.lowest)
				}
				if p.match(.comma) {
					if p.check(.rcbr) {
						break
					}
					continue
				}
				tok = p.cur()
				continue
			}
			// `@<ident>:` field keys (e.g. `@allocator:`)
			key_expr := if p.cur().kind == .at && p.peek(1).kind == .ident {
				at_tok := p.cur()
				p.next() // consume `@`
				name_tok := p.cur()
				p.next() // consume ident
				p.ast.make_expr(ast.IdentExpr{
					pos:      at_tok.pos().extend(name_tok.pos())
					value:    '@${name_tok.lexeme}'
					scope_id: p.facts.cur_scope_id()
				})
			} else if p.cur().kind.is_keyword() && p.peek(1).kind == .colon {
				// NOTE: allows for keyword as field keys (e.g. `type:`)
				name_tok := p.cur()
				p.next() // consume keyword
				p.ast.make_expr(ast.IdentExpr{
					pos:      name_tok.pos()
					value:    name_tok.lexeme
					scope_id: p.facts.cur_scope_id()
				})
			} else {
				p.expr(.lowest)
			}

			p.expect(.colon) or {
				return p.error_expr('(${@FILE_LINE}) could not parse struct or union init field expression: ${err.msg()}',
					pos: p.cur().pos()
				)
			}

			value_expr := p.expr(.lowest)
			// TODO: limit amount of entries!?
			fields << ast.KeyValueExpr{
				key:   key_expr
				value: value_expr
			}
			if p.match(.comma) {
				if p.check(.rcbr) {
					// Allow trailing `,`. E.g.: Struct{1 ,2, 3,}
					break
				}
				continue
			}
			tok = p.cur()
		}
		if p.cur().kind != .rcbr {
			return p.error_expr('(${@FILE_LINE}) expected .rcbr ("}") but got "${p.cur().kind}" at end of struct or union init expression.',
				pos: start_pos.extend(p.cur().pos())
			)
		}
	}

	assert p.mode == .fmt || origin_scope_id != ''
	return p.ast.make_expr(ast.UnionOrStructInitExpr{
		pos:             start_pos
		type_ident:      ident.lexeme
		is_union:        false
		fields:          fields
		origin_scope_id: origin_scope_id
		poly_args:       poly_args
	})
}

pub fn (mut p Parser) array_init_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}

	mut tok := p.cur()
	start_pos := tok.pos()
	p.expect(.lsbr) or {
		return p.error_expr('(${@FILE_LINE}) could not parse array init expression: ${err.msg()}',
			pos: start_pos
		)
	}
	mut type := types.Type(types.Err{
		value: w.WError{
			area: .parser
			pos:  start_pos
			text: '(${@FILE_LINE}) could not resolve type for array'
		}
	})
	if p.match(.rsbr) {
		// []<type>{<init>}
		value_pos := p.cur().pos()
		type = p.type()
		if type.is_unknown() {
			return p.error_expr('(${@FILE_LINE}) expected a known type for array',
				pos: p.cur().pos()
			)
		}
		if err := p.check_array_value_type(type, value_pos) {
			return p.ast.make_expr(ast.ErrorExpr{
				pos:   value_pos
				value: err.value
			})
		}
		p.expect(.lcbr) or {
			return p.error_expr('(${@FILE_LINE}) could not parse array initializer expression: ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		// `[]<Type>{len: .., cap: .., init: .., @allocator: ..}` (all optional)
		mut len_expr := ast.ExprId(0)
		mut cap_expr := ast.ExprId(0)
		mut init_expr := ast.ExprId(0)
		mut alloc_expr := ast.ExprId(0)
		for !p.check(.rcbr) && !p.done() {
			is_at_key := p.cur().kind == .at && p.peek(1).kind == .ident
			if is_at_key {
				p.next() // consume `@`
			}
			if p.cur().kind != .ident || p.peek(1).kind != .colon {
				return p.error_expr('(${@FILE_LINE}) array initializer expects `key: value` entries (len, cap, init, ${w.c_at_allocator_key})',
					pos: start_pos.extend(p.cur().pos())
				)
			}
			key_tok := p.cur()
			key := if is_at_key { '@${key_tok.lexeme}' } else { key_tok.lexeme }
			p.next() // ident
			p.next() // colon
			value := p.expr(.lowest)
			match key {
				w.c_array_len_field {
					len_expr = value
				}
				w.c_array_cap_field {
					cap_expr = value
				}
				w.c_array_init_key {
					init_expr = value
				}
				w.c_at_allocator_key {
					alloc_expr = value
				}
				else {
					p.ast.errors << w.make_error(.parser, 'array initializer does not accept `${key}:` key, use `len`, `cap`, `init` or `${w.c_at_allocator_key}`',
						pos: start_pos.extend(key_tok.pos())
					)
				}
			}
			if p.match(.comma) {
				continue
			}
			break
		}

		// NOTE: no "p.expect(.rcbr) or { ... }" here since the caller (primary_expr) does a p.next()...
		if !p.check(.rcbr) {
			return p.error_expr('(${@FILE_LINE}) could not parse end of array initializer expression: expected "}" got ".${p.cur().kind}"',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		if !p.state.in_field_default {
			p.facts.stats.desugar.array_init_expr++
		}
		return p.ast.make_expr(ast.ArrayInitExpr{
			pos:       start_pos
			type:      type
			init:      init_expr
			cap:       cap_expr
			len:       len_expr
			allocator: alloc_expr
		})
	}

	tok = p.cur()
	mut exprs := []ast.ExprId{}
	mut fixed_size_expr := ast.ExprId(0)
	if tok.kind != .rsbr {
		for !p.done() {
			exprs << p.expr(.lowest)
			// TODO: limit amount of entries!?
			if p.match(.comma) {
				if p.check(.rsbr) {
					// Allow trailing `,`. E.g.: [1 ,2, 3,]
					break
				}
				continue
			}
			// After single expr + `]` + a fixed-array `<type>{`, fixed-size `[<length expr>]<Type>{...}`
			if exprs.len == 1 && p.check(.rsbr) && p.fixed_array_lookahead_matches(p.index) {
				fixed_size_expr = exprs[0]
				exprs = []
			}
			break
		}
	}
	// NOTE: no "p.expect(.rsbr) or { ... }" here since the caller (primary_expr) does a p.next()...
	if p.cur().kind != .rsbr {
		return p.error_expr('(${@FILE_LINE}) unexpected token "${tok.kind}" after array init expression.',
			pos: start_pos.extend(p.cur().pos())
		)
	}

	if fixed_size_expr != 0 {
		return p.finish_fixed_array_init_expr(start_pos, fixed_size_expr)
	}

	// Element type is inferred by cat from `exprs[0]` during `resolve_types`.
	if !p.state.in_field_default {
		p.facts.stats.desugar.array_init_expr++
	}
	return p.ast.make_expr(ast.ArrayInitExpr{
		pos:   start_pos
		type:  types.c_type_unknown
		exprs: exprs
		// init  ExprId
		// cap   ExprId
		len: p.ast.make_expr(ast.BasicLitExpr{
			pos:   start_pos
			kind:  .integer
			value: '${exprs.len}'
		})
	})
}

// fixed_array_lookahead_matches returns `true` when the tokens after `[<expr>]` form a fixed-size array type followed
// by `{` (e.g. `[<length expr>]<Type>{`, `[N][M]<Type>{`).
// fixed_array_lookahead_matches returns `false` for cases like `[[1,2,3]][0]`.
// `start_idx` is the index of the `]` we just looked past.
fn (p &Parser) fixed_array_lookahead_matches(start_idx int) bool {
	mut tok, mut idx := p.peek_over(1, start_idx)
	// Skip any leading `&` chain of `&T`, `&&T`, ...
	for tok.kind == .amp {
		tok, idx = p.peek_over(1, idx)
	}
	// loop any chain of `[<expr>]` brackets so `[N][M]<Type>{` can be recognized
	for tok.kind == .lsbr {
		mut depth := 1
		for depth > 0 {
			tok, idx = p.peek_over(1, idx)
			match tok.kind {
				.lsbr { depth++ }
				.rsbr { depth-- }
				.eof { return false }
				else {}
			}
		}
		tok, idx = p.peek_over(1, idx)
		for tok.kind == .amp {
			tok, idx = p.peek_over(1, idx)
		}
	}
	// `[N]chan T{`
	for tok.kind == .key_chan {
		tok, idx = p.peek_over(1, idx)
	}
	is_type_token := tok.kind == .ident || tok.kind == .key_fn
		|| w.is_complex_type_ident(tok.lexeme)
	if !is_type_token {
		return false
	}
	tok, idx = p.peek_over(1, idx)
	// Skip `<module>.` so `[N]othermod.Type{` can be recognized
	mod_tok, mod_idx := p.peek_over(1, idx)
	if tok.kind == .dot && mod_tok.kind == .ident {
		tok, idx = p.peek_over(1, mod_idx)
	}
	// Skip `.<...>` (polymorphic type argument list) so `[N]Box.<int>{` can be recognized
	poly_tok, poly_idx := p.peek_over(1, idx)
	if tok.kind == .dot && poly_tok.kind == .lt {
		mut depth := 1
		tok, idx = p.peek_over(1, poly_idx)
		for depth > 0 {
			match tok.kind {
				.lt { depth++ }
				.gt { depth-- }
				.right_shift { depth -= 2 }
				.ge { depth-- }
				.eof { return false }
				else {}
			}
			tok, idx = p.peek_over(1, idx)
		}
	}
	return tok.kind == .lcbr
}

// finish_fixed_array_init_expr parses the trailing `<type>{<exprs|init:>}` part of `[<length expr>]<Type>{...}`.
fn (mut p Parser) finish_fixed_array_init_expr(start_pos w.Pos, size_expr ast.ExprId) ast.ExprId {
	p.expect(.rsbr) or {
		return p.error_expr('(${@FILE_LINE}) expected "]" closing fixed-size array type: ${err.msg()}',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	value_pos := p.cur().pos()
	value_type := p.type()
	if value_type.is_unknown() {
		return p.error_expr('(${@FILE_LINE}) expected a known element type for fixed-size array',
			pos: p.cur().pos()
		)
	}
	if err := p.check_array_value_type(value_type, value_pos) {
		return p.ast.make_expr(ast.ErrorExpr{
			pos:   value_pos
			value: err.value
		})
	}
	p.expect(.lcbr) or {
		return p.error_expr('(${@FILE_LINE}) could not parse fixed-size array initializer: ${err.msg()}',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	mut exprs := []ast.ExprId{}
	mut init_expr := ast.ExprId(0)
	if !p.check(.rcbr) {
		// `[<length expr>]<Type>{<key>: <expr>}` only accepts `init:`; any other key is an error.
		if p.cur().kind == .ident && p.peek(1).kind == .colon {
			key_tok := p.cur()
			p.next() // ident
			p.next() // colon
			init_expr = p.expr(.lowest)
			if key_tok.lexeme != w.c_array_init_key {
				p.ast.errors << w.make_error(.cat, 'fixed-size array initializer does not accept `${key_tok.lexeme}:` key',
					pos: start_pos.extend(key_tok.pos())
				)
			}
		} else {
			for !p.done() {
				exprs << p.expr(.lowest)
				if p.match(.comma) {
					if p.check(.rcbr) {
						break
					}
					continue
				}
				break
			}
		}
	}
	if !p.check(.rcbr) {
		return p.error_expr('(${@FILE_LINE}) expected "}" closing fixed-size array initializer, got "${p.cur().kind}"',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	type := p.make_fixed_array_type(size_expr, value_type)
	return p.ast.make_expr(ast.ArrayInitExpr{
		pos:      start_pos
		type:     type
		exprs:    exprs
		init:     init_expr
		len:      size_expr
		is_fixed: true
	})
}

pub fn (mut p Parser) map_init_expr() ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}

	mut tok := p.cur()
	start_pos := tok.pos()
	p.expect(.hash) or {
		return p.error_expr('(${@FILE_LINE}) could not parse map init expression: ${err.msg()}',
			pos: start_pos
		)
	}

	// Key/value types are inferred by cat from `kv_exprs[0]` during `resolve_types`.
	// For `#[K]V{}` (empty map) the parser sets them via `p.type()` below.
	mut key_type := types.c_type_unknown
	mut value_type := types.c_type_unknown
	mut kv_exprs := []ast.KeyValueExpr{}
	mut alloc_expr := ast.ExprId(0)

	// #{...}
	if p.match(.lcbr) {
		tok = p.cur()
		if tok.kind != .rcbr {
			for !p.done() {
				kv_tok_start := p.cur()
				key_expr := p.expr(.lowest)
				p.expect(.colon) or {
					return p.error_expr('(${@FILE_LINE}) could not parse map key/value pair expression: ${err.msg()}',
						pos: kv_tok_start.pos().extend(p.cur().pos())
					)
				}

				value_expr := p.expr(.lowest)
				// TODO: limit amount of entries!?
				kv_exprs << ast.KeyValueExpr{
					key:   key_expr
					value: value_expr
				}
				if p.match(.comma) {
					if p.check(.rcbr) {
						// Allow trailing `,`. E.g.: #{1 ,2, 3,}
						break
					}
					continue
				}
				// entries may omit comma (like struct init fields)
				if p.cur().kind != .rcbr && p.cur().pos().line > p.prev().pos().line {
					continue
				}
				break
			}
		} else {
			return p.error_expr('(${@FILE_LINE}) initialization of empty maps are not allowed. Use #[<type>]<type>{} instead',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		if p.cur().kind != .rcbr {
			return p.error_expr('(${@FILE_LINE}) expected "}" but got "${p.cur().kind}" at end of map init expression.',
				pos: start_pos.extend(p.cur().pos())
			)
		}
	} else if p.match(.lsbr) {
		// #[<type>]<type>{...}
		tok = p.cur()
		key_type = p.type()
		p.expect(.rsbr) or {
			return p.error_expr('(${@FILE_LINE}) could not parse empty map type expression: ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		value_type = p.type()
		p.expect(.lcbr) or {
			return p.error_expr('(${@FILE_LINE}) could not parse start of empty map init expression: ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		// `#[K]V{@allocator: <expr>}` - only `@allocator:` is accepted
		for !p.check(.rcbr) && !p.done() {
			is_at_key := p.cur().kind == .at && p.peek(1).kind == .ident
			if is_at_key {
				p.next() // consume `@`
			}
			if p.cur().kind != .ident || p.peek(1).kind != .colon {
				return p.error_expr('(${@FILE_LINE}) explicit "#[K]V{}" map init expects `${w.c_at_allocator_key}: <expr>` or an empty `{}`; got ".${p.cur().kind}"',
					pos: start_pos.extend(p.cur().pos())
				)
			}
			key_tok := p.cur()
			key := if is_at_key { '@${key_tok.lexeme}' } else { key_tok.lexeme }
			p.next() // ident
			p.next() // colon
			value := p.expr(.lowest)
			if key == w.c_at_allocator_key {
				alloc_expr = value
			} else {
				p.ast.errors << w.make_error(.parser, 'explicit "#[K]V{}" map init only accepts `${w.c_at_allocator_key}:` (not `${key}:`)',
					pos: start_pos.extend(key_tok.pos())
				)
			}
			if p.match(.comma) {
				continue
			}
			break
		}
		// NOTE: no "p.expect(.rcbr) or { ... }" here since the caller (primary_expr) does a p.next()...
		if !p.check(.rcbr) {
			return p.error_expr('(${@FILE_LINE}) could not parse end of map init expression: expected "}" got ".${p.cur().kind}"',
				pos: start_pos.extend(p.cur().pos())
			)
		}
	}

	if !p.state.in_field_default {
		p.facts.stats.desugar.map_init_expr++
	}
	return p.ast.make_expr(ast.MapInitExpr{
		pos:        start_pos
		key_type:   key_type
		value_type: value_type
		kv_exprs:   kv_exprs
		allocator:  alloc_expr
	})
}

pub fn comp_time_expr(mut p Parser) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	p.expect(.dollar) or {
		return p.error_expr('(${@FILE_LINE}) parsing compile time expression failed: ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	tok := p.cur()
	start_pos := tok.pos()

	p.expect(.ident) or {
		return p.error_expr('(${@FILE_LINE}) could not parse identifier of compile time expression: ${err.msg()}',
			pos: start_pos
		)
	}
	ident := tok.lexeme

	compile_time_ident := w.CompileTimeIdent.from(ident) or {
		// TODO: add error test
		return p.error_expr('(${@FILE_LINE}) unsupported compile time expression type "${ident}": ${err.msg()}',
			pos: start_pos
		)
	}

	// `$typeof(<type>)` parses its `( ... )` operand explicitly so member access
	// (e.g. `$typeof(T).fields`) binds outside the CompTimeExpr node
	if compile_time_ident == .typeof {
		is_poly_arg := p.peek(1).kind == .ident && p.peek(2).kind == .dot && p.peek(3).kind == .lt
		p.expect(.lpar) or {
			return p.error_expr('(${@FILE_LINE}) `\$typeof` expects `\$typeof(<type>)`',
				pos: start_pos
			)
		}
		mut poly_arg := []types.Type{}
		if is_poly_arg {
			poly_arg << p.type()
		}
		inner := if is_poly_arg { ast.c_nothing } else { p.expr(.lowest) }
		p.expect(.rpar) or {
			return p.error_expr('(${@FILE_LINE}) expected `)` to close `\$typeof(`',
				pos: p.cur().pos()
			)
		}
		if p.mode != .fmt {
			p.facts.stats.comptime.typeof_expr++
			if p.state.depth > 0 && p.state.decl_stack.len > 0 {
				mut decl_data := p.state.decl_stack.pop()
				decl_data.hints.clear(.compile_time_const)
				p.state.decl_stack << decl_data
			}
		}
		return p.ast.make_expr(ast.CompTimeExpr{
			pos:       start_pos
			ident:     .typeof
			expr:      inner
			poly_args: poly_arg
		})
	}
	if compile_time_ident == .for {
		return p.error_expr('(${@FILE_LINE}) `\$for` is a statement, it can not be used as an expression',
			pos: start_pos
		)
	}

	// for the compiler intrinsic `$to.<T>(<ptr>)` (desugars to `*&T(<ptr>)`)
	if compile_time_ident == .to {
		return p.comptime_to_expr(start_pos)
	}

	// `$sizeof(&T)` / `$sizeof([N]T)` / `$sizeof(T.<...>)`
	is_poly_operand := p.peek(1).kind == .ident && p.peek(2).kind == .dot && p.peek(3).kind == .lt
	if compile_time_ident == .sizeof && p.check(.lpar)
		&& (is_poly_operand || p.peek(1).kind in [token.Kind.amp, .lsbr]!) {
		p.next() // consume `(`
		type := p.type()
		p.expect(.rpar) or {
			return p.error_expr('(${@FILE_LINE}) expected `)` to close `\$sizeof(`',
				pos: p.cur().pos()
			)
		}
		if p.mode != .fmt {
			p.facts.stats.comptime.sizeof_expr++
			if p.state.depth > 0 && p.state.decl_stack.len > 0 {
				mut decl_data := p.state.decl_stack.pop()
				decl_data.hints.clear(.compile_time_const)
				p.state.decl_stack << decl_data
			}
		}
		return p.ast.make_expr(ast.CompTimeExpr{
			pos:       start_pos
			ident:     .sizeof
			expr:      ast.c_nothing
			poly_args: [type]
		})
	}

	// $if in expression position: `x :: $if flag { a } $else { b }`
	if compile_time_ident == .if {
		inner := p.comptime_if_expr(true)
		if p.mode != .fmt {
			p.facts.stats.comptime.if_expr++
		}
		return p.ast.make_expr(ast.CompTimeExpr{
			pos:   start_pos
			ident: compile_time_ident
			expr:  inner
		})
	}

	// `$returned` (no operand) is desugared by CAT to the variable a given function is returning *inside* `defer {}` ...
	if compile_time_ident == .returned {
		if p.mode == .fmt {
			return p.ast.make_expr(ast.CompTimeExpr{
				pos:   start_pos
				ident: compile_time_ident
				expr:  ast.c_nothing
			})
		}
		if !p.state.in_defer {
			return p.error_expr('(${@FILE_LINE}) `\$returned` is only allowed inside `defer` blocks',
				pos: start_pos
			)
		}
		p.state.defer_uses_returned = true
		return p.ast.make_expr(ast.IdentExpr{
			pos:      start_pos
			value:    w.c_defer_returned_ident
			scope_id: p.facts.cur_scope_id()
		})
	}

	// Use higher binding power for $sizeof, $offsetof, ... so that `$sizeof(int) + x` doesn't consume `+ x` as part of sizeof's inner expression.
	bp := if compile_time_ident in [w.CompileTimeIdent.sizeof, .offsetof]! {
		token.Precedence.call
	} else {
		token.Precedence.ltgt
	}
	expr := p.expr(bp) // TODO: the .ltgt may not work for all cases, it was adjusted for `assert $run ... == 24` in "tests/common/compile_time_assert_run_const_in_main_test.w"
	if compile_time_ident == .run {
		run_expr := p.ast.expr(expr)
		if run_expr !is ast.CallExpr && run_expr !is ast.ErrorExpr {
			return p.error_expr('(${@FILE_LINE}) `\$run` expects a call, like `\$run f()`',
				pos: start_pos.extend(run_expr.pos_bug())
			)
		}
	}

	if p.mode != .fmt {
		match compile_time_ident {
			.run {
				p.facts.stats.comptime.run_expr++
			}
			.system_library {
				p.facts.stats.comptime.system_library_expr++
			}
			.library {
				p.facts.stats.comptime.library_expr++
			}
			.sizeof {
				p.facts.stats.comptime.sizeof_expr++
			}
			.offsetof {
				p.facts.stats.comptime.offsetof_expr++
			}
			.foreign {}
			.if, .load, .code, .import, .println, .print, .eprintln, .eprint, .error, .flag, .c,
			.returned, .typeof, .for, .to {}
		}
		if p.state.depth > 0 && p.state.decl_stack.len > 0 {
			mut decl_data := p.state.decl_stack.pop()
			decl_data.hints.clear(.compile_time_const)
			p.state.decl_stack << decl_data
		}
	}

	return p.ast.make_expr(ast.CompTimeExpr{
		pos:   start_pos
		ident: compile_time_ident
		expr:  expr
	})
}

// comptime_to_expr parses `$to.<T>(<ptr>)` and desugars it to `*&T(<ptr>)`.
fn (mut p Parser) comptime_to_expr(start_pos w.Pos) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	if !(p.cur().kind == .dot && p.peek(1).kind == .lt) {
		return p.error_expr('(${@FILE_LINE}) `\$to` expects `\$to.<T>(<ptr>)`',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	p.next() // consume `.`
	poly_args := p.parse_poly_arg_list()
	if poly_args.len != 1 {
		return p.error_expr('(${@FILE_LINE}) `\$to` expects exactly one type argument, got ${poly_args.len}',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	type := poly_args[0]
	if type is types.PolyValue {
		return p.error_expr('(${@FILE_LINE}) `\$to` expects a type argument, not a value',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	p.expect(.lpar) or {
		return p.error_expr('(${@FILE_LINE}) `\$to` expects `\$to.<T>(<ptr>)`: ${err.msg()}',
			pos: start_pos.extend(p.cur().pos())
		)
	}
	inner := p.expr(.lowest)
	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) expected `)` to close `\$to.<T>(`: ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	pos := start_pos.extend(p.cur().pos())
	if p.mode == .fmt {
		return p.ast.make_expr(ast.CompTimeExpr{
			pos:       pos
			ident:     .to
			poly_args: poly_args
			expr:      inner
		})
	}
	cast := p.ast.make_expr(ast.CastExpr{
		pos:  pos
		type: type.with_refs(type.refs() + 1)
		expr: inner
	})
	return p.ast.make_expr(ast.PrefixExpr{
		pos:      pos
		operator: token.make(.star, '*', pos)
		right:    cast
	})
}
