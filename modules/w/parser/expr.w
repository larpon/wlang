// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.lexer
$import w.token
$import w.types

c_string_at_markers :: '`@(<allocator>)`, `@temp`, `@error` and `@comptime`'

pub fn number_expr(prefix string, tok token.Token) ast.Expr {
	lit := tok.lexeme
	is_base :: int(lit.len) > 1 && lit.at(0) == `0` && (lit.at(1) == `x` || lit.at(1) == `X` || lit.at(1) == `o` || lit.at(1) == `O` || lit.at(1) == `b` || lit.at(1) == `B`)
	kind :: if !is_base && (lit.contains_u8(`.`) || lit.contains_u8(`e`) || lit.contains_u8(`E`)) {
		ast.BasicLitKind.float
	} else {
		.integer
	}
	return ast.Expr{
		kind: .basic_lit
		pos:  tok.pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: kind
				value:    if prefix == '' { lit } else { '${prefix}${lit}' }
			}
		}
	}
}

pub fn primary_expr(p &Parser) ast.ExprId {
	tok := p.cur()
	defer {
		p.next()
	}
	match tok.kind {
		.number {
			return p.code_ast.make_expr(number_expr('', tok))
		}
		.string {
			return p.string_expr()
		}
		.rune {
			return p.code_ast.make_expr(ast.Expr{
				kind: .basic_lit
				pos:  tok.pos
				data: ast.ExprData{
					lit: ast.BasicLitData{
						lit_kind: .rune
						value:    if int(tok.lexeme.len) >= 2 {
							tok.lexeme.substr(1, int(tok.lexeme.len) - 1, p.code_ast.allocator)
						} else {
							''
						}
					}
				}
			})
		}
		.ident {
			return p.ident_expr()
		}
		.key_nil {
			return p.code_ast.make_expr(ast.Expr{kind: .nil_lit, pos: tok.pos})
		}
		.key_none {
			return p.code_ast.make_expr(ast.Expr{kind: .nil_lit, pos: tok.pos, is_none: true})
		}
		.key_true {
			return p.code_ast.make_expr(ast.Expr{
				kind: .basic_lit
				pos:  tok.pos
				data: ast.ExprData{
					lit: ast.BasicLitData{lit_kind: .bool, value: 'true'}
				}
			})
		}
		.key_false {
			return p.code_ast.make_expr(ast.Expr{
				kind: .basic_lit
				pos:  tok.pos
				data: ast.ExprData{
					lit: ast.BasicLitData{lit_kind: .bool, value: 'false'}
				}
			})
		}
		.lsbr {
			return p.array_init_expr()
		}
		.hash {
			return p.map_init_expr()
		}
		else {
			return p.error_expr('(${@code.file}:${@code.line}) no match for primary expression for Kind${tok.kind} (${tok.lexeme}).'@error,
				pos: tok.pos
			)
		}
	}
}

pub fn (p &Parser) expr(bp token.Precedence) ast.ExprId {
	tok := p.cur()

	// Set some state to better be able to guide to map declaration
	if p.prev().kind == .lcbr || tok.kind == .lcbr {
		p.state.is_inside_scope = true
	} else if p.prev().kind == .rcbr || tok.kind == .rcbr {
		p.state.is_inside_scope = false
	}

	prefix_fn :: p.prefix_lu[int(tok.kind)]
	if prefix_fn == nil {
		if p.state.is_inside_scope && p.match(.colon) {
			return p.error_expr('(${@code.file}:${@code.line}) use `#{...}` or `#[Type]Type{}` to declare maps'@error,
				pos: tok.pos
			)
		}

		return p.error_expr('(${@code.file}:${@code.line}) no (Prefix/NUD) lookup for Kind${tok.kind} (${tok.lexeme})'@error,
			pos: tok.pos
		)
	}

	left := prefix_fn(p)
	tok = p.cur()

	for tok.kind != .eof && int(bp) < int(tok.precedence()) {
		// HACK: for e.g. `assert x == 100\n *ptr = ...` and `assert x\n [1, 2]`, where the token
		// starts a new statement instead of continuing this expression. Same approach V uses :/
		if tok.kind in [4]token.Kind{.star, .dash, .amp, .lsbr} && tok.pos.line != p.prev().pos.line {
			return left
		}
		// `.name:` on a new line is the next map key or field, not a member of this expression
		if tok.kind == .dot && tok.pos.line != p.prev().pos.line && p.peek_kind(1) == .ident && p.peek_kind(2) == .colon {
			return left
		}
		// HACK: a keyword followed by `:` is (could be?) a field key (e.g. `in:`, `type:`) :/
		if tok.kind.is_keyword() && p.peek_kind(1) == .colon {
			return left
		}
		infix_fn :: p.infix_lu[int(tok.kind)]
		if infix_fn == nil {
			return left
		}
		left = infix_fn(p, left)
		tok = p.cur()
	}

	return left
}

// grouping_expr (Prefix/NUD) parses code like `(<expr>)`.
pub fn grouping_expr(p &Parser) ast.ExprId {
	start_pos := p.cur().pos
	p.expect(.lpar) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse start in group expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	expr :: p.expr(.lowest)
	p.expect(.rpar) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse end in group expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .group
		pos:  start_pos
		data: ast.ExprData{
			group: ast.GroupData{left: expr}
		}
	})
}

// context_expr (Prefix/NUD) parses the `context` keyword as an expression.
pub fn context_expr(p &Parser) ast.ExprId {
	start_pos := p.cur().pos
	p.expect(.key_context) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse context expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	p.facts.code.has_context = true
	return p.code_ast.make_expr(ast.Expr{kind: .context_expr, pos: start_pos})
}

// spawn_expr (Prefix/NUD) parses `spawn <CallExpr>`.
pub fn spawn_expr(p &Parser) ast.ExprId {
	start_pos := p.cur().pos
	p.expect(.key_spawn) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse `spawn` expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}

	call_id := p.expr(.postfix)
	call :: p.code_ast.expr(call_id)
	if call.kind != .call {
		return p.error_expr('(${@code.file}:${@code.line}) `spawn` expects a function or method call'@error,
			pos:     start_pos
			details: w.Details{
				text: 'only a call can run on a thread, write `spawn f(...)` or `spawn obj.method(...)`'
			}
		)
	}
	if call.data.call.or_block != ast.c_nothing || call.data.call.propagate != .none {
		return p.error_expr('(${@code.file}:${@code.line}) a `spawn`ed call cannot use `or { }` or `!`'@error,
			pos:     start_pos
			details: w.Details{
				text: 'option/result can be handled on the value `.wait()` returns'
			}
		)
	}
	p.facts.code.has_spawn = true
	p.dotted_idents[w.c_async_module] = true // `spawn` implicitly `$import` `async` module
	p.code_ast.set_expr(call_id, ast.Expr{
		kind: .call
		pos:  start_pos
		data: ast.ExprData{
			call: ast.CallData{
				left:      call.data.call.left
				scope_id:  call.data.call.scope_id
				or_block:  call.data.call.or_block
				propagate: call.data.call.propagate
				is_spawn:  true
				exprs:     call.data.call.exprs
				poly_args: call.data.call.poly_args
			}
		}
	})
	return call_id
}

// enum_value_expr (Prefix/NUD) parses `.<ident>` as an enum field shorthand.
pub fn enum_value_expr(p &Parser) ast.ExprId {
	start_pos := p.cur().pos
	p.expect(.dot) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse enum value expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}

	// NOTE: Allow keywords in enum field names (e.g. `.nil`, `.true`, `.return`)
	if !(p.cur_kind() == .ident || p.cur_kind().is_keyword()) {
		return p.error_expr('(${@code.file}:${@code.line}) expected identifier after "." in enum value expression'@error,
			pos: p.cur().pos
		)
	}
	p.next()
	field_ident :: p.peek(-1).lexeme
	p.facts.stats.desugar.enum_value_expr++
	return p.code_ast.make_expr(ast.Expr{
		kind: .enum_value
		pos:  start_pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    field_ident
				scope_id: p.facts.cur_scope_id()
			}
		}
	})
}

// comptime_const_expr parses `@<namespace>.<ident>` (e.g., `@os.linux`, `@arch.amd64`, `@code.line`).
pub fn comptime_const_expr(p &Parser) ast.ExprId {
	start_pos := p.cur().pos
	p.expect(.at) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse builtin constant: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	ns_tok :: p.cur()
	p.expect(.ident) or {
		return p.error_expr('expected namespace after `@` (e.g., `@os`, `@arch`, `@code`)',
			pos: start_pos
		)
	}
	namespace := ns_tok.lexeme

	p.expect(.dot) or {
		return p.error_expr('expected `.` after `@${namespace}`'@error,
			pos: p.cur().pos
		)
	}

	ident_tok := p.cur()
	// `fn` is a keyword but we support `@code.fn`
	if ident_tok.kind == .key_fn {
		p.next()
	} else {
		p.expect(.ident) or {
			return p.error_expr('expected identifier after `@${namespace}.`'@error,
				pos: p.cur().pos
			)
		}
	}

	if p.mode != .fmt && namespace == 'code' && ident_tok.lexeme == 'fn' {
		fn_name :: if p.state.fn_frames.len > 0 {
			p.state.fn_frames[p.state.fn_frames.len - 1].name
		} else {
			w.c_main_fn_ident
		}
		return p.code_ast.make_expr(ast.Expr{
			kind: .basic_lit
			pos:  start_pos.extend(ident_tok.pos)
			data: ast.ExprData{
				lit: ast.BasicLitData{
					lit_kind: .string
					value:    fn_name
					raw:      fn_name
					hints:    .all
				}
			}
		})
	}

	p.facts.stats.comptime.const_expr++
	if namespace == 'd' && ident_tok.lexeme !in p.facts.recognized_defines {
		p.facts.recognized_defines[ident_tok.lexeme.clone(p.facts.allocator)] = true
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .comptime_const
		pos:  start_pos.extend(ident_tok.pos)
		data: ast.ExprData{
			ct_const: ast.ComptimeConstData{
				namespace: namespace
				value:     ident_tok.lexeme
			}
		}
	})
}

pub fn (p &Parser) ident_expr() ast.ExprId {
	if !p.check(.ident) {
		return p.error_expr('(${@code.file}:${@code.line}) expected ident but got "${p.cur_kind()}'@error,
			pos: p.cur().pos
		)
	}

	tok :: p.cur()

	ident := tok.lexeme

	next_kind :: p.peek_kind(1)

	// c'...' C string literal
	if next_kind == .string && ident == 'c' {
		p.next() // consume the `c` ident, advance to the string token
		return p.cstring_expr()
	}

	if next_kind == .lpar && types.prim_from_ident(ident) != .unknown {
		// Parse primitive type casts like `x :: u32(y)`
		return p.cast_expr()
	}

	if next_kind == .lcbr && p.is_type_ident(ident) {
		return p.union_or_struct_init_expr()
	}
	if next_kind == .dot {
		// `List.<int>{...}` polymorphic type parameter
		if p.peek_kind(2) == .lt && p.is_type_ident(ident) {
			return p.union_or_struct_init_expr()
		}
		// NOTE: `<mod>.<Type>{...}` and `<mod>.<Type>.<int>{...}` module struct init
		if p.peek_kind(2) == .ident && p.is_import(ident) && p.is_type_ident(p.peek(2).lexeme)
			&& (p.peek_kind(3) == .lcbr || (p.peek_kind(3) == .dot && p.peek_kind(4) == .lt)) {
			return p.union_or_struct_init_expr()
		}
		// `<mod>.<Type>{<field>: ...}` with `<mod>` not `$import`ed in this file: `<field>:` can only start a struct init
		if p.peek_kind(2) == .ident && p.peek_kind(3) == .lcbr && p.peek_kind(4) == .ident && p.peek_kind(5) == .colon
			&& p.peek_kind(6) != .key_for && p.is_type_ident(p.peek(2).lexeme) && !p.is_import(ident) {
			p.record_error('(${@code.file}:${@code.line}) unknown module "${ident}", did you `\$import ${ident}`?'@error,
				pos: tok.pos
			)

			// `record_error` consumed `<mod>`
			p.next() // consume `.`
			return p.union_or_struct_init_expr()
		}
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .ident
		pos:  tok.pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    ident
				scope_id: p.facts.cur_scope_id()
			}
		}
	})
}

// cast_expr parses `<Type>(<expr>)` (e.g. `i16(x)`, `&void(s)`).
pub fn (p &Parser) cast_expr() ast.ExprId {
	type_tok :: p.cur()
	start_pos := type_tok.pos
	target_type :: p.type()
	p.expect(.lpar) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected "(" after type "${type_tok.lexeme}" in cast expression: ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}
	inner :: p.expr(.lowest)
	if !p.check(.rpar) {
		return p.error_expr('(${@code.file}:${@code.line}) expected ")" as end of cast expression, got "${p.cur_kind()}"'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .cast_expr
		pos:  start_pos.extend(p.cur().pos)
		data: ast.ExprData{
			group: ast.GroupData{
				left: inner
				tid:  target_type
			}
		}
	})
}

// cstring_expr parses the string token of a `c'...'` C string literal.
pub fn (p &Parser) cstring_expr() ast.ExprId {
	tok := p.cur()
	delim :: if int(tok.lexeme.len) > 0 {
		tok.lexeme.substr(0, 1, p.code_ast.allocator)
	} else {
		''
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  tok.pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .cstring
				value:    parse_string_expr_value(tok.lexeme, p.code_ast.allocator)
				raw:      p.literal_raw(tok.lexeme)
				delim:    delim
				hints:    .all
			}
		}
	})
}

struct StringAtMarkerRetRes {
	at_expr     ast.ExprId // allocator, ast.c_nothing = none
	is_temp     bool
	is_error    bool
	is_comptime bool
	failed      bool // `true` when the marker could not be parsed (error already recorded)
}

pub fn (p &Parser) string_expr() ast.ExprId {
	tok := p.cur()
	if is_raw_string_lexeme(tok.lexeme) {
		return p.raw_string_expr()
	}
	delim :: if int(tok.lexeme.len) > 0 {
		tok.lexeme.substr(0, 1, p.code_ast.allocator)
	} else {
		''
	}
	marker := StringAtMarkerRetRes{}
	has_marker := false
	if p.at_string_marker(tok) {
		marker = p.string_at_marker()
		if marker.failed {
			// the marker error is already recorded
			return p.code_ast.make_expr(ast.Expr{kind: .error_expr, pos: p.cur().pos})
		}
		has_marker = true
	}
	// the parts are the tree's (`strs`, `fmts`, `raws`), the rest goes with it
	parts :: parse_string_interpolation(tok.lexeme, p.code_ast.allocator)
	if parts.ok {
		expr_ids := []ast.ExprId{cap: int(parts.exprs.len), @allocator: p.code_ast.allocator}
		for i, src in parts.exprs {
			expr_ids << p.parse_inter_source(src, tok.pos, tok.pos.index + parts.starts[i])
		}
		raws := if p.mode == .fmt { parts.raws } else { []string{@allocator: p.code_ast.allocator} }
		p.facts.stats.desugar.string_inter_expr++
		return p.code_ast.make_expr(ast.Expr{
			kind: .string_inter
			pos:  tok.pos
			data: ast.ExprData{
				sinter: p.code_ast.add_sinter_data(ast.StringInterData{
					delim:       delim
					scope_id:    p.facts.cur_scope_id()
					at_expr:     marker.at_expr
					is_comptime: marker.is_comptime
					is_temp:     marker.is_temp
					is_error:    marker.is_error
					strs:        parts.values
					raws:        raws
					exprs:       expr_ids
					fmts:        parts.fmts
				})
			}
		})
	}
	if has_marker {
		// NOTE: `<literal string>@...` is interpolation with no parts in which case W the string literal will be
		// cloned *by* allocator e.g. `'abc'@(a)` copies 'abc' into `a`, `'abc'@comptime` resolves to the literal (i.e. nothing happens)
		strs := []string{cap: 1, @allocator: p.code_ast.allocator}
		strs << parse_string_expr_value(tok.lexeme, p.code_ast.allocator)
		raws := []string{@allocator: p.code_ast.allocator}
		if p.mode == .fmt {
			raws << p.literal_raw(tok.lexeme)
		}
		p.facts.stats.desugar.string_inter_expr++
		return p.code_ast.make_expr(ast.Expr{
			kind: .string_inter
			pos:  tok.pos
			data: ast.ExprData{
				sinter: p.code_ast.add_sinter_data(ast.StringInterData{
					delim:       delim
					scope_id:    p.facts.cur_scope_id()
					at_expr:     marker.at_expr
					is_comptime: marker.is_comptime
					is_temp:     marker.is_temp
					is_error:    marker.is_error
					strs:        strs
					raws:        raws
				})
			}
		})
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  tok.pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .string
				value:    parse_string_expr_value(tok.lexeme, p.code_ast.allocator)
				raw:      p.literal_raw(tok.lexeme)
				delim:    delim
				hints:    .all
			}
		}
	})
}

// raw_string_expr parses a raw string literal `r'...'`.
fn (p &Parser) raw_string_expr() ast.ExprId {
	tok := p.cur()
	if p.at_string_marker(tok) {
		return p.error_expr('(${@code.file}:${@code.line}) a raw string literal takes no `@` marker'@error, pos: tok.pos)
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  tok.pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .string
				value:    parse_string_expr_value(tok.lexeme, p.code_ast.allocator)
				delim:    tok.lexeme.substr(1, 2, p.code_ast.allocator)
				is_raw:   true
				hints:    .all
			}
		}
	})
}

// literal_raw returns the "raw", as wriiten, source of `lexeme`
fn (p &Parser) literal_raw(lexeme string) string {
	if p.mode != .fmt || int(lexeme.len) < 2 {
		return ''
	}
	return lexeme.substr(1, int(lexeme.len) - 1, p.code_ast.allocator)
}

// at_string_marker returns `true` when `tok` is directly followed by a postfix `@`.
// NOTE: `@` must be adjacent (no space) and on the same source line as the string literal :/ FFS language design is hard...
fn (p &Parser) at_string_marker(tok token.Token) bool {
	at := p.peek(1)
	tp :: tok.pos
	return at.kind == .at && at.pos.line == tp.line && at.pos.index == tp.index + int(tok.lexeme.len)
}

// string_at_marker parses postfix `@(<allocator>)`, `@temp`, `@error` or `@comptime`.
// string_at_marker returns the allocator expression and a `bool` for which was written (`@temp`/`@error`/`@comptime`).
fn (p &Parser) string_at_marker() StringAtMarkerRetRes {
	p.next() // now on `@`
	at :: p.cur()
	nxt := p.peek(1)
	if nxt.pos.line != at.pos.line || nxt.pos.index != at.pos.index + 1 {
		p.record_error('(${@code.file}:${@code.line}) expected a marker directly after `@`, valid markers are ${c_string_at_markers}'@error,
			pos: at.pos
		)
		return StringAtMarkerRetRes{failed: true}
	}
	if nxt.kind == .lpar {
		p.next() // now on `(`
		p.next() // now on the first allocator expression token
		alloc_id :: p.expr(.lowest)
		if !p.check(.rpar) {
			p.record_error('(${@code.file}:${@code.line}) expected ")" as end of `@(<allocator>)` string literal marker, got "${p.cur_kind()}"'@error,
				pos: p.cur().pos
			)
			return StringAtMarkerRetRes{failed: true}
		}
		return StringAtMarkerRetRes{at_expr: alloc_id}
	}
	if nxt.kind == .ident && nxt.lexeme == 'temp' {
		p.next()
		// sugar for `@(context.temp_allocator)`
		return StringAtMarkerRetRes{at_expr: p.context_allocator_expr(w.c_temp_allocator_field, nxt.pos), is_temp: true}
	}
	if nxt.kind == .ident && nxt.lexeme == 'error' {
		p.next()
		// sugar for `@(context.error_allocator)`
		return StringAtMarkerRetRes{at_expr: p.context_allocator_expr(w.c_error_allocator_field, nxt.pos), is_error: true}
	}
	if nxt.kind == .ident && nxt.lexeme == 'comptime' {
		p.next()
		return StringAtMarkerRetRes{is_comptime: true}
	}
	p.record_error('(${@code.file}:${@code.line}) unknown string literal marker `@${nxt.lexeme}`, valid markers are ${c_string_at_markers}'@error,
		pos: at.pos
	)
	return StringAtMarkerRetRes{failed: true}
}

// context_allocator_expr returns a `context.<field>` member expression.
fn (p &Parser) context_allocator_expr(field string, pos w.Pos) ast.ExprId {
	p.facts.code.has_context = true
	ctx :: p.code_ast.make_expr(ast.Expr{kind: .context_expr})
	return p.code_ast.make_expr(ast.Expr{
		kind: .member
		pos:  pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    field
				scope_id: p.facts.cur_scope_id()
				left:     ctx
			}
		}
	})
}

// parse_inter_source parses `${...}`. `source` starts at `index` in the input.
fn (p &Parser) parse_inter_source(source string, pos w.Pos, index int) ast.ExprId {
	l := lexer.make(
		wtrace:    p.config.wtrace
		input_id:  pos.input_id
		buffer:    source.bytes(p.code_ast.allocator)
		allocator: p.allocator
	)
	sub_tokens := l.lex_all()
	defer {
		token.free_lexemes(sub_tokens, l.buffer, p.allocator)
		sub_tokens.free()
		l.free()
	}
	if int(l.errors.len) > 0 {
		return p.error_expr('(${@code.file}:${@code.line}) interpolation: cannot lex `${source}`'@error,
			pos: pos
		)
	}
	for i := 0; i < int(sub_tokens.len); i++ {
		tp := &sub_tokens[i]
		tp.pos = w.Pos{
			...pos
			index: index + tp.pos.index
			len:   int(tp.lexeme.len)
		}
	}
	tokens :: sub_tokens
	old_tokens :: p.tokens
	old_index :: p.index
	p.tokens = tokens
	p.index = -1
	p.next()
	expr_id :: p.expr(.lowest)
	trailing :: p.cur_kind()
	p.tokens = old_tokens
	p.index = old_index
	if trailing != .eof {
		return p.error_expr('(${@code.file}:${@code.line}) interpolation `${source}` unexpected `${trailing}` token, expected .eof'@error,
			pos: pos
		)
	}
	return expr_id
}

// infix_expr parses code like `<left expr> <operator> <right expr>`. For example: `a + b`.
// An "infix expression" is also known as "binary expression" and LED/Left Denotation/led
pub fn infix_expr(p &Parser, left ast.ExprId) ast.ExprId {
	tok_operator := p.cur()
	p.next()
	right :: p.expr(tok_operator.precedence())
	if tok_operator.kind == .key_in || tok_operator.kind == .not_in {
		// the CAT rewrite stage desugars it (`cat/rewrite_in_array.w`)
		p.facts.stats.desugar.in_expr++
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .infix
		pos:  tok_operator.pos
		data: ast.ExprData{
			infix: ast.InfixData{
				left:     left
				right:    right
				operator: tok_operator
			}
		}
	})
}

fn (p &Parser) is_type_param_ident(id ast.ExprId) bool {
	e :: p.code_ast.expr(id)
	if e.kind != .ident || e.data.ident.value.len != 1 {
		return false
	}
	letter :: e.data.ident.value[0]
	return letter >= `A` && letter <= `Z`
}

// if_prefix_expr parses `if` in expression position (e.g. `x :: if cond { 1 } else { 2 }`)
pub fn if_prefix_expr(p &Parser) ast.ExprId {
	return p.if_expr(true)
}

// match_prefix_expr parses `match` in expression position (e.g. `x :: match v { ... }`)
pub fn match_prefix_expr(p &Parser) ast.ExprId {
	return p.match_expr(true)
}

// prefix_expr parses code like `-<expr>` where `-` is the prefix.
// An "prefix expression" is also known as NUD/Null Denotation/nud.
pub fn prefix_expr(p &Parser) ast.ExprId {
	tok_operator :: p.cur()
	if tok_operator.kind == .not {
		prev := p.prev()
		// `$if` lexes `if` as an ident
		if prev.kind in c_value_end_kinds && prev.pos.line == tok_operator.pos.line
			&& !(prev.kind == .ident && prev.lexeme == 'if') {
			return p.error_expr('`!` is used for calls that returns a result (`!T`)',
				pos: tok_operator.pos
			)
		}
	}
	if tok_operator.kind == .amp {
		// NOTE: The special case `&<Type>(<expr>)` (a reference cast, not address-of).
		depth := 1
		for p.peek(i8(depth)).kind == .amp {
			depth++
			if depth == 255 {
				return p.error_expr('(${@code.file}:${@code.line}) too many reference characters `&`. Use fewer `&` in `&&&&&<Type>`'@error,
					pos: tok_operator.pos
				)
			}
		}
		type_tok := p.peek(i8(depth))
		after :: p.peek(i8(depth + 1))
		if after.kind == .lpar && type_tok.kind == .ident
			&& (w.is_primitive_type_ident(type_tok.lexeme) || w.is_type_ident(type_tok.lexeme)) {
			result := p.cast_expr()
			p.next() // eat `)`
			return result
		}
		// Oooof... module cast: `&<module>.<Type>(<expr>)`
		member_tok := p.peek(i8(depth + 2))
		if after.kind == .dot && type_tok.kind == .ident && !w.is_type_ident(type_tok.lexeme) && member_tok.kind == .ident
			&& w.is_type_ident(member_tok.lexeme) && p.peek(i8(depth + 3)).kind == .lpar {
			result :: p.cast_expr()
			p.next() // eat `)`
			return result
		}
	}
	p.next()
	right := p.expr(.prefix)
	if tok_operator.kind == .amp && !p.state.in_field_default && p.code_ast.expr(right).kind == .struct_init {
		p.facts.stats.desugar.heap_init_expr++
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .prefix
		pos:  tok_operator.pos
		data: ast.ExprData{
			prefix: ast.PrefixData{
				operator: tok_operator
				right:    right
			}
		}
	})
}

// assignment_expr (Infix/LED)
pub fn assignment_expr(p &Parser, left ast.ExprId) ast.ExprId {
	tok_operator := p.cur()

	// De-sugar `<left>++` to `<left> = <left> + 1`
	if tok_operator.kind == .plus_plus {
		p.next()
		one := p.code_ast.make_expr(number_expr('', token.make(.number, '1', tok_operator.pos)))
		infix := p.code_ast.make_expr(ast.Expr{
			kind: .infix
			pos:  tok_operator.pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     left
					right:    one
					operator: token.make(.plus, '+', tok_operator.pos)
				}
			}
		})
		return p.code_ast.make_expr(ast.Expr{
			kind: .assign
			pos:  tok_operator.pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     left
					right:    infix
					operator: token.make(.assign, '=', tok_operator.pos)
					src_op:   tok_operator
				}
			}
		})
	} else if tok_operator.kind == .dash_dash {
		// De-sugar `<left>--` to `<left> = <left> - 1`
		p.next()
		one :: p.code_ast.make_expr(number_expr('', token.make(.number, '1', tok_operator.pos)))
		infix := p.code_ast.make_expr(ast.Expr{
			kind: .infix
			pos:  tok_operator.pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     left
					right:    one
					operator: token.make(.dash, '-', tok_operator.pos)
				}
			}
		})
		return p.code_ast.make_expr(ast.Expr{
			kind: .assign
			pos:  tok_operator.pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     left
					right:    infix
					operator: token.make(.assign, '=', tok_operator.pos)
					src_op:   tok_operator
				}
			}
		})
	}
	p.next()
	if tok_operator.kind == .assign && p.state.in_modify && p.is_type_param_ident(left) {
		// `T = <type>` binds type parameter `T` of the instance to `<type>`
		type_arg := []types.TypeId{cap: 1, @allocator: p.code_ast.allocator}
		type_arg << p.type()
		type_expr :: p.code_ast.make_expr(ast.Expr{
			kind: .comptime_expr
			pos:  tok_operator.pos
			data: ast.ExprData{
				ct: ast.ComptimeExprData{
					ct_ident:  .type_arg
					poly_args: type_arg
				}
			}
		})
		return p.code_ast.make_expr(ast.Expr{
			kind: .assign
			pos:  tok_operator.pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     left
					right:    type_expr
					operator: tok_operator
					src_op:   tok_operator
				}
			}
		})
	}
	right :: p.expr(tok_operator.precedence())

	// Map compound assignment operator to its binary operator for de-sugaring.
	// `<left> X= <right>` -> `<left> = <left> X <right>`
	binary_op := match tok_operator.kind {
		.assign { token.Kind.assign }
		.plus_assign { .plus }
		.dash_assign { .dash }
		.star_assign { .star }
		.slash_assign { .slash }
		.mod_assign { .mod }
		.and_assign { .amp }
		.or_assign { .pipe }
		.xor_assign { .xor }
		.left_shift_assign { .left_shift }
		.right_shift_assign { .right_shift }
		.unsigned_right_shift_assign { .unsigned_right_shift }
		.boolean_and_assign { .and }
		.boolean_or_assign { .or }
		else { .unknown }
	}
	if binary_op == .unknown {
		panic('(${@code.file}:${@code.line}) unhandled compound assignment operator')
	}

	if binary_op == .assign {
		return p.code_ast.make_expr(ast.Expr{
			kind: .assign
			pos:  tok_operator.pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     left
					right:    right
					operator: tok_operator
					src_op:   tok_operator
				}
			}
		})
	}

	// De-sugar `<left> <op>= <right>` to `<left> = <left> <op> <right>`
	infix :: p.code_ast.make_expr(ast.Expr{
		kind: .infix
		pos:  tok_operator.pos
		data: ast.ExprData{
			infix: ast.InfixData{
				left:     left
				right:    right
				operator: token.make(binary_op, tok_operator.lexeme.trim_right('=', p.code_ast.allocator), tok_operator.pos)
			}
		}
	})
	return p.code_ast.make_expr(ast.Expr{
		kind: .assign
		pos:  tok_operator.pos
		data: ast.ExprData{
			infix: ast.InfixData{
				left:     left
				right:    infix
				operator: token.make(.assign, '=', tok_operator.pos)
				src_op:   tok_operator
			}
		}
	})
}

pub fn call_expr(p &Parser, left ast.ExprId) ast.ExprId {
	tok :: p.cur()
	start_pos := tok.pos

	// NOTE: no "p.expect(.lpar) or { ... }" here since the caller (primary_expr) does a p.next()...
	if tok.kind != .lpar {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse call expression. Expected "(", but got "${tok.lexeme}"'@error,
			pos: start_pos
		)
	}

	expr := left
	for !p.done() {
		if p.match(.lpar) {
			expr = finish_call(p, start_pos, expr)
		} else {
			break
		}
	}

	return expr
}

fn finish_call(p &Parser, start_pos w.Pos, callee ast.ExprId) ast.ExprId {
	tok :: p.cur()
	call_args := []ast.ExprId{cap: 4, @allocator: p.code_ast.allocator}
	kv_fields := []ast.KeyValue{@allocator: p.code_ast.allocator}
	kv_mode := false
	kv_start_pos := tok.pos

	p.state.decl_stack << DeclData{
		hints: .all
	}
	defer {
		p.state.decl_stack.delete(p.state.decl_stack.len - 1)
	}

	if tok.kind != .rpar {
		for !p.done() {
			cur := p.cur()
			// Trailing struct params ("named arguments") `x(<ident>: <expr>, ...)` (incl. keywords `alias:`)
			if (cur.kind == .ident || cur.kind.is_keyword()) && p.peek_kind(1) == .colon {
				if !kv_mode {
					kv_start_pos = cur.pos
					kv_mode = true
				}
				key_expr :: p.code_ast.make_expr(ast.Expr{
					kind: .ident
					pos:  cur.pos
					data: ast.ExprData{
						ident: ast.IdentData{
							value:    cur.lexeme
							scope_id: p.facts.cur_scope_id()
						}
					}
				})
				p.next() // consume ident
				p.expect(.colon) or {
					return p.error_expr('(${@code.file}:${@code.line}) expected ":" after named argument key: ${err.msg()}'@error,
						pos: p.cur().pos
					)
				}
				value_expr :: p.expr(.lowest)
				kv_fields << ast.KeyValue{
					key:   key_expr
					value: value_expr
				}
			} else {
				if kv_mode {
					return p.error_expr('(${@code.file}:${@code.line}) positional argument(s) after named argument(s) is not allowed'@error,
						pos: cur.pos
					)
				}
				call_args << p.expr(.lowest)
			}
			if p.match(.comma) {
				continue
			}
			// entries may omit comma (like struct init fields)
			if kv_mode && p.cur_kind() == .ident && p.peek_kind(1) == .colon {
				continue
			}
			break
		}
	}

	if kv_mode {
		if int(kv_fields.len) > w.c_max_fn_parameters {
			return p.error_expr('(${@code.file}:${@code.line}) named argument list of call is longer than the allowed ${w.c_max_fn_parameters}'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}
		call_args << p.code_ast.make_expr(ast.Expr{
			kind: .struct_init
			pos:  kv_start_pos
			data: ast.ExprData{
				struct_ini: ast.StructInitData{
					value:           w.c_deferred_struct_type_ident
					origin_scope_id: p.facts.cur_scope_id()
					kvs:             kv_fields
				}
			}
		})
	}

	if int(call_args.len) > w.c_max_fn_parameters {
		return p.error_expr('(${@code.file}:${@code.line}) argument list of call is longer than the allowed ${w.c_max_fn_parameters}'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}

	p.expect(.rpar) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse end of call expression: ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	// `or { }` block
	or_block := ast.c_nothing
	propagate := ast.Propagate.none
	if p.cur_kind() == .key_or {
		p.next() // consume `or`
		or_block = p.block_stmt()
	} else if p.cur_kind() in [2]token.Kind{.not, .question} {
		propagate = if p.cur_kind() == .question { .option } else { .error }
		p.next() // consume `!` / `?`
	}

	return p.code_ast.make_expr(ast.Expr{
		kind: .call
		pos:  start_pos
		data: ast.ExprData{
			call: ast.CallData{
				left:      callee
				scope_id:  p.facts.cur_scope_id()
				or_block:  or_block
				propagate: propagate
				exprs:     call_args
			}
		}
	})
}

// index_expr parses code like `<left expr>[<index expr>]`
pub fn index_expr(p &Parser, left ast.ExprId) ast.ExprId {
	tok :: p.cur()
	start_pos :: tok.pos

	p.expect(.lsbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse end of index access expression: ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	idx_expr :: p.expr(.lowest)

	p.expect(.rsbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse end of index access expression: ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	// `or { }` block
	or_block := ast.c_nothing
	if p.cur_kind() == .key_or {
		p.next() // consume `or`
		or_block = p.block_stmt()
		// the CAT rewrite stage desugars it (`cat/rewrite_index_or.w`)
		p.facts.stats.desugar.index_or_expr++
	}

	return p.code_ast.make_expr(ast.Expr{
		kind: .index
		pos:  start_pos
		data: ast.ExprData{
			index: ast.IndexData{
				left:     left
				right:    idx_expr
				or_block: or_block
			}
		}
	})
}

// is_cur_module_type returns `mod.Type` if cur token (after `&`) is considered a module type, or `''`.
fn (p &Parser) is_cur_module_type() string {
	n := i8(0)
	for p.peek(n).kind == .amp {
		n++
	}
	mod_tok :: p.peek(n)
	type_tok := p.peek(n + 2)
	if mod_tok.kind == .ident && p.peek(n + 1).kind == .dot && type_tok.kind == .ident
		&& w.is_type_ident(type_tok.lexeme) {
		return '${mod_tok.lexeme}.${type_tok.lexeme}'@(p.allocator)
	}
	return ''
}

// fn_expr_starts_method_receiver returns `true` if the parser is at the start of a method receiver,
// NOTE: Disambiguates `fn (a int) ...` (method on int) from anonymous fns like `fn (a int) int { ... }` or `fn (a int) { ... }`
// a method *must* be followed by `<method_name>(` after ending `)`.
fn (p &Parser) fn_expr_starts_method_receiver() bool {
	if p.cur_kind() != .lpar {
		return false
	}
	// `) <ident> (` is unique to a method declaration.
	ri := p.peek_over_index(1, p.index)
	if p.token_at(ri).kind != .ident {
		return false
	}
	idx := p.scan_receiver_type(ri)
	if idx < 0 {
		return false
	}
	idx = p.peek_over_index(1, idx)
	if p.token_at(idx).kind != .rpar {
		return false
	}
	idx = p.peek_over_index(1, idx)
	tok := p.token_at(idx)
	// NOTE: keywords are valid method names (e.g. `match`), except `fn`...
	// Comparison operators are valid method names (`fn (a &Foo) == (b &Foo) bool`).
	if tok.kind != .ident && !tok.kind.is_cmp_operator() && !tok.kind.is_arith_operator()
		&& !(tok.kind.is_keyword() && tok.kind != .key_fn) {
		return false
	}
	idx = p.peek_over_index(1, idx)
	return p.token_at(idx).kind == .lpar
}

// scan_receiver_type returns the index of the last token of the receiver type starting after `idx`, or `-1`.
fn (p &Parser) scan_receiver_type(idx int) int {
	i := p.peek_over_index(1, idx)
	tok := p.token_at(i)
	for tok.kind == .amp {
		i = p.peek_over_index(1, i)
		tok = p.token_at(i)
	}
	if tok.kind == .dollar {
		// `$T` polymorphic receiver
		i = p.peek_over_index(1, i)
		if p.token_at(i).kind != .ident {
			return -1
		}
		return i
	}
	if tok.kind == .hash {
		// Map `#[K]V`: skip `#`, scan the `[K]` brackets then the value type
		i = p.peek_over_index(1, i) // `#` -> `[`
		if p.token_at(i).kind != .lsbr {
			return -1
		}
		depth := 1
		for depth > 0 {
			i = p.peek_over_index(1, i)
			match p.token_at(i).kind {
				.lsbr { depth++ }
				.rsbr { depth-- }
				.eof { return -1 }
				else {}
			}
		}
		return p.scan_receiver_type(i)
	} else if tok.kind == .lsbr {
		// Array `[]T` / fixed `[N]T` scan to the matching `]` then the element type
		depth := 1
		for depth > 0 {
			i = p.peek_over_index(1, i)
			match p.token_at(i).kind {
				.lsbr { depth++ }
				.rsbr { depth-- }
				.eof { return -1 }
				else {}
			}
		}
		return p.scan_receiver_type(i)
	}
	// single-token base type (primitive/struct ident), optionally followed by `.<...>` type arguments
	after_i := p.peek_over_index(1, i)
	if p.token_at(after_i).kind == .dot {
		mod_type_i := p.peek_over_index(1, after_i)
		if p.token_at(mod_type_i).kind == .ident {
			// `mod.Type` type of *another* module
			return mod_type_i
		}
		lt_i := p.peek_over_index(1, after_i)
		if p.token_at(lt_i).kind == .lt {
			depth := 1
			j := lt_i
			for depth > 0 {
				j = p.peek_over_index(1, j)
				match p.token_at(j).kind {
					.lt { depth++ }
					.gt { depth-- }
					.right_shift { depth -= 2 }
					.eof { return -1 }
					else {}
				}
			}
			return j
		}
	}
	return i
}

// fn_expr parses code like `fn <(r Receiver)> <ident>(<parameter,>?) <{block stmt}>`
pub fn fn_expr(p &Parser) ast.ExprId {
	start_pos := p.cur().pos
	fn_token_index :: p.index
	p.expect(.key_fn) or {
		return p.error_expr('(${@code.file}:${@code.line}) error parsing start of function declaration statement ${err.msg()}'@error,
			pos: start_pos
		)
	}
	scope_def_id := p.facts.cur_scope_id()

	// NOTE: for checking `$returned` placement
	saved_in_defer :: p.state.in_defer
	p.state.in_defer = false
	defer {
		p.state.in_defer = saved_in_defer
	}

	captures := []ast.FnCapture{@allocator: p.code_ast.allocator}
	parameters := []ast.FnParam{@allocator: p.code_ast.allocator}
	is_method := false
	receiver_ident := token.make(.error, '', start_pos)
	receiver_type := p.types_reg.tid_unknown()
	if p.fn_expr_starts_method_receiver() {
		p.expect(.lpar) or {
			return p.error_expr('(${@code.file}:${@code.line}) error parsing start of receiver for method declaration statement ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}

		// receiver for method
		receiver_ident = p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@code.file}:${@code.line}) error parsing receiver ident of method declaration statement ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}
		receiver_type_start := p.cur().pos
		receiver_module_type := p.is_cur_module_type()
		receiver_type = p.type()
		if receiver_module_type != '' {
			mod_name :: receiver_module_type.all_before('.', p.allocator)
			p.errors << w.make_error(.parser, 'a method can not be declared on `${receiver_module_type}`, a type of the module `${mod_name}`'@error,
				pos: receiver_type_start.extend(p.prev().pos)
			)
			p.allocator.free(mod_name.str)
			p.allocator.free(receiver_module_type.str)
		}
		if p.types_reg.is_ref(receiver_type) {
			receiver_base_kind :: p.types_reg.kind_of(p.types_reg.with_refs(receiver_type, 0))
			if receiver_base_kind == .array {
				return p.error_expr('method receiver cannot be `&[]Type`. Arrays are always passed by reference, use `[]Type` instead',
					pos: receiver_type_start
				)
			}
			if receiver_base_kind == .map_type {
				return p.error_expr('method receiver cannot be `&#[K]V`. Maps are always passed by reference, use `#[K]V` instead',
					pos: receiver_type_start
				)
			}
		}
		p.expect(.rpar) or {
			return p.error_expr('(${@code.file}:${@code.line}) no ")" found at end of method declaration statement ${err.msg()}'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}
		is_method = true
	} else {
		// Captured variables
		if p.match(.lsbr) {
			for !p.done() {
				by_ref := p.match(.amp)
				capture_ident :: p.cur()
				p.expect(.ident) or {
					return p.error_expr('(${@code.file}:${@code.line}) no identifier found in capture list for function declaration statement ${err.msg()}'@error,
						pos: p.cur().pos
					)
				}
				captures << ast.FnCapture{
					ident:  capture_ident.lexeme
					by_ref: by_ref
				}
				if p.match(.comma) {
					continue
				}
				break
			}
			p.expect(.rsbr) or {
				return p.error_expr('(${@code.file}:${@code.line}) no "]" found at end of capture list for function declaration statement ${err.msg()}'@error,
					pos: p.cur().pos
				)
			}
		}
	}

	if is_method && p.cur_kind().is_arith_operator() && p.peek_kind(1) == .lpar {
		return p.error_expr('operator method `${p.cur().lexeme}` is not supported, only comparison operators (`==`, `!=`, `<`, `<=`, `>`, `>=`) can be method names'@error,
			pos: p.cur().pos
		)
	}

	if p.state.decl_stack.len == 0 {
		// NOTE: This accounts for when parsing inline anonymous functions like:
		// `thrice(fn (a int) { println(a) })`
		p.state.decl_stack << DeclData{
			hints: .all
		}

		// Pop them again after parsing for a sanitized stack
		defer(fn) {
			p.state.decl_stack.delete(p.state.decl_stack.len - 1)
		}
	}

	decl_data := p.state.decl_stack.pop()
	is_anonymous := false
	// Guarantees an ident for *all* functions
	ident := ''
	if p.match(.ident) {
		ident = p.peek(-1).lexeme
	} else if is_method && p.cur_kind().is_keyword() && p.peek_kind(1) == .lpar {
		// NOTE: allow keyword as method name (e.g. `match`)
		ident = p.cur().lexeme
		p.next() // consume keyword
	} else if is_method && p.cur_kind().is_cmp_operator() && p.peek_kind(1) == .lpar {
		ident = p.cur().lexeme
		p.next() // consume operator
	} else {
		is_anonymous = true
		def_last :: scope_def_id.all_after_last('.', p.allocator)
		named_by_decl :: decl_data.ident != '' && decl_data.ident != def_last && decl_data.value_token_index == fn_token_index
		p.allocator.free(def_last.str)
		if !named_by_decl {
			p.state.anonymous++
			ident = p.facts.intern('anon_${p.state.anonymous}'@(p.facts.allocator))
		} else {
			ident = decl_data.ident
		}
	}
	outer_ident :: decl_data.ident
	decl_data.ident = ident
	p.state.decl_stack << decl_data
	if is_anonymous {
		defer(fn) {
			if p.state.decl_stack.len > 0 {
				top := p.state.decl_stack.pop()
				top.ident = outer_ident
				p.state.decl_stack << top
			}
		}
	}

	// `fn f.<$T>(...)`
	poly_params :: if !is_anonymous { p.parse_poly_param_decls() } else { []ast.PolyParamDecl{@allocator: p.code_ast.allocator} }

	if int(captures.len) > w.c_max_closure_captures {
		return p.error_expr('(${@code.file}:${@code.line}) capture list of "${ident}" is longer than the allowed ${w.c_max_closure_captures}'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}

	p.expect(.lpar) or {
		return p.error_expr('(${@code.file}:${@code.line}) no "(" found in function "${ident}" declaration statement ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	if is_method {
		parameters << ast.FnParam{
			pos:   receiver_ident.pos
			ident: receiver_ident.lexeme
			tid:   receiver_type
		}
	}

	seen_variadic := false
	for !p.done() && p.cur_kind() != .rpar {
		param_ident :: p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@code.file}:${@code.line}) no identifier found in function "${ident}" parameters declaration statement ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}

		// `<ident> ...<type>` variadic parameter
		is_variadic :: p.match(.ellipsis)
		if is_variadic && seen_variadic {
			return p.error_expr('(${@code.file}:${@code.line}) function "${ident}" cannot declare more than one variadic parameter'@error,
				pos: param_ident.pos
			)
		}
		seen_variadic = seen_variadic || is_variadic

		tid := p.type()
		// NOTE: Quirk: a variadic param is "seen" in the body as an array of the element type.
		param_type :: if is_variadic {
			p.types_reg.add_array(tid)
		} else {
			tid
		}
		parameters << ast.FnParam{
			pos:         param_ident.pos
			ident:       param_ident.lexeme
			tid:         param_type
			is_variadic: is_variadic
		}
		if p.match(.comma) {
			continue
		}
		break
	}

	p.expect(.rpar) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse end of "${ident}" call expression ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	return_type := types.c_tid_nothing
	if p.cur_kind() == .not {
		// `!T` result return type (or `!` when no value type follows).
		p.next()
		inner := if p.cur_kind() in c_value_type_start_kinds || p.at_poly_param() {
			p.type()
		} else {
			p.types_reg.tid_void()
		}
		return_type = p.types_reg.add(types.TypeRec{
			kind: .result
			data: types.TypeData{wrap: types.WrapData{value_type: inner}}
		})
	} else if p.cur_kind() == .question {
		// `?T` option return type (or `?` when no value type follows).
		p.next()
		inner :: if p.cur_kind() in c_value_type_start_kinds || p.at_poly_param() {
			p.type()
		} else {
			p.types_reg.tid_void()
		}
		return_type = p.types_reg.add(types.TypeRec{
			kind: .option
			data: types.TypeData{wrap: types.WrapData{value_type: inner}}
		})
	} else if p.cur_kind() in c_value_type_start_kinds || p.at_poly_param() {
		return_type = p.type()
	}

	body_segment := if is_method {
		rrec :: p.types_reg.get(receiver_type)
		recv_ident :: if rrec.refs > 0 && (rrec.kind == .primitive || rrec.kind == .void_type || rrec.kind == .nil_type) {
			p.types_reg.ident(receiver_type)
		} else {
			p.types_reg.bare_ident(p.types_reg.with_refs(receiver_type, 0))
		}
		p.facts.intern('${recv_ident}.${ident}'@(p.facts.allocator))
	} else {
		ident
	}
	p.facts.scope_enter(body_segment)

	// `$modify { ... }` block between fn signature and fn body (NOTE: polymorphic fns ONLY)
	modify_body := ast.c_nothing
	if p.at_combined_ident(.dollar, 'modify') {
		p.next() // consume `$`
		p.next() // consume `modify`
		saved_in_modify :: p.state.in_modify
		p.state.in_modify = true
		modify_body = p.block_stmt()
		p.state.in_modify = saved_in_modify
	}

	// Check for trailing `$foreign <ident>`.
	is_foreign :: p.at_combined_ident(.dollar, w.c_comptime_foreign_ident)

	// If `$foreign` no body `{ ... }` follows.
	if is_foreign {
		p.expect(.dollar) or {
			p.facts.scope_leave()
			return p.error_expr('(${@code.file}:${@code.line}) error parsing `\$foreign` declaration: ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}
		p.expect(.ident) or {
			p.facts.scope_leave()
			return p.error_expr('(${@code.file}:${@code.line}) error parsing `\$foreign` declaration identifier: ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}
		lib_tok :: p.cur()
		p.expect(.ident) or {
			p.facts.scope_leave()
			return p.error_expr('(${@code.file}:${@code.line}) expected library identifier after `\$foreign`: ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}
		foreign_lib :: lib_tok.lexeme

		foreign_symbol := ''
		if p.cur_kind() == .string {
			// The optional `<symbol>` in `$foreign <lib> '<symbol>'`
			sym_tok :: p.cur()
			sym_pos := sym_tok.pos
			p.expect(.string) or {
				p.facts.scope_leave()
				return p.error_expr('(${@code.file}:${@code.line}) error parsing `\$foreign` symbol literal: ${err.msg()}'@error,
					pos: p.cur().pos
				)
			}
			foreign_symbol = parse_string_expr_value(sym_tok.lexeme, p.code_ast.allocator)
			if foreign_symbol == ident {
				p.facts.scope_leave()
				return p.error_expr('(${@code.file}:${@code.line}) `\$foreign` symbol "${foreign_symbol}" and function name "${ident}" are the same. Use just `\$foreign ${foreign_lib}`'@error,
					pos: sym_pos
				)
			}
		}

		p.facts.scope_leave()
		foreign_body :: p.code_ast.make_stmt(ast.Stmt{
			kind: .block
			pos:  p.cur().pos
			data: ast.StmtData{
				block: ast.BlockData{is_scoped: false}
			}
		})
		return p.code_ast.make_expr(ast.Expr{
			kind: .fn_expr
			pos:  start_pos
			data: ast.ExprData{
				fn: p.code_ast.add_fn_data(ast.FnExprData{
					value:          ident
					scope_id:       scope_def_id
					body:           foreign_body
					return_tid:     return_type
					is_method:      is_method
					is_anonymous:   is_anonymous
					foreign_lib:    foreign_lib
					foreign_symbol: foreign_symbol
					params:         parameters
					captures:       captures
				})
			}
		})
	}

	saved_in_fn_body :: p.state.in_fn_body
	p.state.in_fn_body = true
	if p.mode != .fmt {
		p.fn_enter(ident, is_method || is_anonymous, parameters.len, return_type, start_pos)
	}
	body :: p.block_stmt(is_scoped: false)
	if p.mode != .fmt {
		p.state.fn_frames.pop()
	}
	p.state.in_fn_body = saved_in_fn_body
	p.facts.scope_leave()

	return p.code_ast.make_expr(ast.Expr{
		kind: .fn_expr
		pos:  start_pos
		data: ast.ExprData{
			fn: p.code_ast.add_fn_data(ast.FnExprData{
				value:        ident
				scope_id:     scope_def_id
				body:         body
				return_tid:   return_type
				is_method:    is_method
				is_anonymous: is_anonymous
				params:       parameters
				captures:     captures
				modify_body:  modify_body
				poly_params:  poly_params
			})
		}
	})
}

// member_expr parses code like `<left>.<ident>`.
pub fn member_expr(p &Parser, left ast.ExprId) ast.ExprId {
	tok := p.cur()
	start_pos := tok.pos

	p.expect(.dot) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse member access expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}

	// `.<T, ...>(...)` explicit type arguments for a polymorphic call
	if p.cur_kind() == .lt {
		return p.finish_poly_args_call(start_pos, left)
	}
	// `.$(<expr>)` comptime dynamic member access (e.g. `x.$(f.name)`)
	if p.cur_kind() == .dollar && p.peek_kind(1) == .lpar {
		p.next() // consume `$`
		p.next() // consume `(`
		dyn_ident := p.expr(.lowest)
		p.expect(.rpar) or {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse end of dynamic member access `.\$(<expr>)`: ${err.msg()}'@error,
				pos: start_pos
			)
		}
		p.facts.stats.comptime.dyn_member_expr++
		return p.code_ast.make_expr(ast.Expr{
			kind: .member
			pos:  start_pos
			data: ast.ExprData{
				ident: ast.IdentData{
					scope_id:  p.facts.cur_scope_id()
					left:      left
					dyn_ident: dyn_ident
				}
			}
		})
	}

	// `.@<ident>` member access (e.g. `context.@allocator`)
	is_at :: p.cur_kind() == .at && p.peek_kind(1) == .ident
	if is_at {
		p.next() // consume `@`
	}
	ident := p.cur()
	// NOTE: Allow keywords in enum field names (e.g. `.nil`, `.true`, `.return`)
	if !(ident.kind == .ident || ident.kind.is_keyword()) {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse identifier of member access expression: expected ".ident" got "${ident.kind}"'@error,
			pos: ident.pos
		)
	}
	p.next()

	left_e := p.code_ast.expr(left)
	for left_e.kind == .group {
		left_e = p.code_ast.expr(left_e.data.group.left)
	}
	if left_e.kind == .ident {
		p.dotted_idents[left_e.data.ident.value] = true
	}

	return p.code_ast.make_expr(ast.Expr{
		kind: .member
		pos:  start_pos
		data: ast.ExprData{
			ident: ast.IdentData{
				value:    if is_at { '@${ident.lexeme}'@(p.code_ast.allocator) } else { ident.lexeme }
				scope_id: p.facts.cur_scope_id()
				left:     left
			}
		}
	})
}

// finish_poly_args_call parses `<callee>.<T, ...>(<args>)` explicit type arguments for a polymorphic function call (e.g. `mem.new.<int>()`).
fn (p &Parser) finish_poly_args_call(start_pos w.Pos, callee ast.ExprId) ast.ExprId {
	poly_args :: p.parse_poly_arg_list(p.code_ast.allocator)
	p.expect(.lpar) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected "(" after `.<...>` type argument list (only calls take explicit type arguments): ${err.msg()}'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	call_id := finish_call(p, start_pos, callee)
	call :: p.code_ast.expr(call_id)
	if call.kind == .call {
		p.code_ast.set_expr(call_id, ast.Expr{
			kind: .call
			pos:  call.pos
			data: ast.ExprData{
				call: ast.CallData{
					left:      call.data.call.left
					scope_id:  call.data.call.scope_id
					or_block:  call.data.call.or_block
					propagate: call.data.call.propagate
					is_spawn:  call.data.call.is_spawn
					exprs:     call.data.call.exprs
					poly_args: poly_args
				}
			}
		})
	}
	return call_id
}

// union_or_struct_init_expr parses `<ident>{ f1: <expr>, f2: ... }` or `<mod>.<ident>{ ... }`.
pub fn (p &Parser) union_or_struct_init_expr() ast.ExprId {
	tok := p.cur()
	start_pos := tok.pos

	origin_scope_id := if p.mode == .fmt { '' } else { p.facts.cur_scope_id() }
	if tok.kind == .ident && p.is_import(tok.lexeme) && p.peek_kind(1) == .dot && p.peek_kind(2) == .ident
		&& p.is_type_ident(p.peek(2).lexeme) {
		mod_ident := tok.lexeme
		p.dotted_idents[mod_ident] = true
		origin_scope_id = p.module_qualified_scope_id(mod_ident)
		p.next() // consume `<mod>`
		p.next() // consume `.`
		tok = p.cur()
	}
	ident :: tok

	p.expect(.ident) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse init expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	if !p.is_type_ident(ident.lexeme) {
		return p.error_expr('(${@code.file}:${@code.line}) expected a type identifier in init expression'@error,
			pos: start_pos
		)
	}

	// `List.<int>{...}` polymorphic type arguments
	poly_args :: p.parse_opt_poly_args(p.code_ast.allocator)

	fields := []ast.KeyValue{@allocator: p.code_ast.allocator}

	// {...}
	if p.match(.lcbr) {
		for !p.done() && p.cur_kind() != .rcbr {
			// `...<expr>` spread operator (e.g. `St{...st1, f: v}`). (NOTE: stored as a `...` keyed field!)
			if p.cur_kind() == .ellipsis {
				ellipsis_tok :: p.cur()
				if int(fields.len) != 0 {
					return p.error_expr('(${@code.file}:${@code.line}) `...` spread must be the first entry in an init expression'@error,
						pos: ellipsis_tok.pos
					)
				}
				p.next() // consume `...`
				fields << ast.KeyValue{
					key:   p.code_ast.make_expr(ast.Expr{
						kind: .ident
						pos:  ellipsis_tok.pos
						data: ast.ExprData{
							ident: ast.IdentData{
								value:    w.c_spread_init_key
								scope_id: p.facts.cur_scope_id()
							}
						}
					})
					value: p.expr(.lowest)
				}
				if p.match(.comma) {
					if p.check(.rcbr) {
						break
					}
					continue
				}
				continue
			}
			// `@<ident>:` field keys (e.g. `@allocator:`)
			key_expr :: if p.cur_kind() == .at && p.peek_kind(1) == .ident {
				at_tok := p.cur()
				p.next() // consume `@`
				name_tok := p.cur()
				p.next() // consume ident
				p.code_ast.make_expr(ast.Expr{
					kind: .ident
					pos:  at_tok.pos.extend(name_tok.pos)
					data: ast.ExprData{
						ident: ast.IdentData{
							value:    '@${name_tok.lexeme}'@(p.code_ast.allocator)
							scope_id: p.facts.cur_scope_id()
						}
					}
				})
			} else if p.cur_kind().is_keyword() && p.peek_kind(1) == .colon {
				// NOTE: allows for keyword as field keys (e.g. `type:`)
				name_tok :: p.cur()
				p.next() // consume keyword
				p.code_ast.make_expr(ast.Expr{
					kind: .ident
					pos:  name_tok.pos
					data: ast.ExprData{
						ident: ast.IdentData{
							value:    name_tok.lexeme
							scope_id: p.facts.cur_scope_id()
						}
					}
				})
			} else {
				p.expr(.lowest)
			}

			p.expect(.colon) or {
				return p.error_expr('(${@code.file}:${@code.line}) could not parse struct or union init field expression: ${err.msg()}'@error,
					pos: p.cur().pos
				)
			}

			value_expr :: p.expr(.lowest)
			fields << ast.KeyValue{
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
		}
		if p.cur_kind() != .rcbr {
			return p.error_expr('(${@code.file}:${@code.line}) expected .rcbr ("}") but got "${p.cur_kind()}" at end of struct or union init expression.'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}
	}

	assert p.mode == .fmt || origin_scope_id != ''
	return p.code_ast.make_expr(ast.Expr{
		kind: .struct_init
		pos:  start_pos
		data: ast.ExprData{
			struct_ini: ast.StructInitData{
				value:           ident.lexeme
				origin_scope_id: origin_scope_id
				kvs:             fields
				poly_args:       poly_args
			}
		}
	})
}

pub fn (p &Parser) array_init_expr() ast.ExprId {
	start_pos := p.cur().pos
	p.expect(.lsbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse array init expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	if p.match(.rsbr) {
		// []<type>{<init>}
		value_pos := p.cur().pos
		tid := p.type()
		if p.types_reg.is_unknown(tid) {
			return p.error_expr('(${@code.file}:${@code.line}) expected a known type for array'@error,
				pos: p.cur().pos
			)
		}
		if !p.check_array_value_type(tid, value_pos) {
			return p.code_ast.make_expr(ast.Expr{kind: .error_expr, pos: value_pos})
		}
		p.expect(.lcbr) or {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse array initializer expression: ${err.msg()}'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}

		// `[]<Type>{len: .., cap: .., init: .., @allocator: ..}` (all optional)
		len_expr := ast.c_nothing
		cap_expr := ast.c_nothing
		init_expr := ast.c_nothing
		alloc_expr := ast.c_nothing
		for !p.check(.rcbr) && !p.done() {
			is_at_key :: p.cur_kind() == .at && p.peek_kind(1) == .ident
			if is_at_key {
				p.next() // consume `@`
			}
			if p.cur_kind() != .ident || p.peek_kind(1) != .colon {
				return p.error_expr('(${@code.file}:${@code.line}) array initializer expects `key: value` entries (len, cap, init, ${w.c_at_allocator_key})'@error,
					pos: start_pos.extend(p.cur().pos)
				)
			}
			key_tok :: p.cur()
			key := if is_at_key { '@${key_tok.lexeme}'@(p.allocator) } else { key_tok.lexeme }
			p.next() // ident
			p.next() // colon
			value :: p.expr(.lowest)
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
					p.code_ast.error_at('array initializer does not accept `${key}:` key, use `len`, `cap`, `init` or `${w.c_at_allocator_key}`'@error, start_pos.extend(key_tok.pos))
				}
			}
			if is_at_key {
				p.allocator.free(key.str)
			}
			if p.match(.comma) {
				continue
			}
			break
		}

		// NOTE: no "p.expect(.rcbr) or { ... }" here since the caller (primary_expr) does a p.next()...
		if !p.check(.rcbr) {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse end of array initializer expression: expected "}" got "${p.cur_kind()}"'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}
		if !p.state.in_field_default {
			p.facts.stats.desugar.array_init_expr++
		}
		return p.code_ast.make_expr(ast.Expr{
			kind: .array_init
			pos:  start_pos
			data: ast.ExprData{
				array_ini: ast.ArrayInitData{
					tid:      tid
					init_id:  init_expr
					cap_id:   cap_expr
					len_id:   len_expr
					alloc_id: alloc_expr
				}
			}
		})
	}

	tok :: p.cur()
	exprs := []ast.ExprId{@allocator: p.code_ast.allocator}
	fixed_size_expr := ast.c_nothing
	if tok.kind != .rsbr {
		for !p.done() {
			exprs << p.expr(.lowest)
			if p.match(.comma) {
				if p.check(.rsbr) {
					// Allow trailing `,`. E.g.: [1 ,2, 3,]
					break
				}
				continue
			}
			// After single expr + `]` + a fixed-array `<type>{`, fixed-size `[<length expr>]<Type>{...}`
			if int(exprs.len) == 1 && p.check(.rsbr) && p.fixed_array_lookahead_matches(p.index) {
				fixed_size_expr = exprs[0]
				exprs.free()
				exprs = []ast.ExprId{@allocator: p.code_ast.allocator}
			}
			break
		}
	}
	// NOTE: no "p.expect(.rsbr) or { ... }" here since the caller (primary_expr) does a p.next()...
	if p.cur_kind() != .rsbr {
		return p.error_expr('(${@code.file}:${@code.line}) unexpected token "${tok.kind}" after array init expression.'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}

	if fixed_size_expr != ast.c_nothing {
		return p.finish_fixed_array_init_expr(start_pos, fixed_size_expr)
	}

	// Element type is inferred by cat from `exprs[0]` during `resolve_types`.
	if !p.state.in_field_default {
		p.facts.stats.desugar.array_init_expr++
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  start_pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				tid:    p.types_reg.tid_unknown()
				len_id: p.code_ast.make_expr(ast.Expr{
					kind: .basic_lit
					pos:  start_pos
					data: ast.ExprData{
						lit: ast.BasicLitData{lit_kind: .integer, value: '${exprs.len}'@(p.code_ast.allocator)}
					}
				})
				exprs:  exprs
			}
		}
	})
}

// fixed_array_lookahead_matches returns `true` when the tokens after `[<expr>]` form a fixed-size array type followed
// by `{` (e.g. `[<length expr>]<Type>{`, `[N][M]<Type>{`).
// fixed_array_lookahead_matches returns `false` for cases like `[[1,2,3]][0]`.
// `start_idx` is the index of the `]` we just looked past.
fn (p &Parser) fixed_array_lookahead_matches(start_idx int) bool {
	idx := p.peek_over_index(1, start_idx)
	tok := p.token_at(idx)
	// Skip any leading `&` chain of `&T`, `&&T`, ...
	for tok.kind == .amp {
		idx = p.peek_over_index(1, idx)
		tok = p.token_at(idx)
	}
	// loop any chain of `[<expr>]` brackets so `[N][M]<Type>{` can be recognized
	for tok.kind == .lsbr {
		depth := 1
		for depth > 0 {
			idx = p.peek_over_index(1, idx)
			tok = p.token_at(idx)
			match tok.kind {
				.lsbr { depth++ }
				.rsbr { depth-- }
				.eof { return false }
				else {}
			}
		}
		idx = p.peek_over_index(1, idx)
		tok = p.token_at(idx)
		for tok.kind == .amp {
			idx = p.peek_over_index(1, idx)
			tok = p.token_at(idx)
		}
	}
	// `[N]chan T{`
	for tok.kind == .key_chan {
		idx = p.peek_over_index(1, idx)
		tok = p.token_at(idx)
	}
	is_type_token :: tok.kind == .ident || tok.kind == .key_fn || w.is_complex_type_ident(tok.lexeme)
	if !is_type_token {
		return false
	}
	idx = p.peek_over_index(1, idx)
	tok = p.token_at(idx)
	// Skip `<module>.` so `[N]othermod.Type{` can be recognized
	mod_idx := p.peek_over_index(1, idx)
	if tok.kind == .dot && p.token_at(mod_idx).kind == .ident {
		idx = p.peek_over_index(1, mod_idx)
		tok = p.token_at(idx)
	}
	// Skip `.<...>` (polymorphic type argument list) so `[N]Box.<int>{` can be recognized
	poly_idx := p.peek_over_index(1, idx)
	if tok.kind == .dot && p.token_at(poly_idx).kind == .lt {
		depth := 1
		idx = p.peek_over_index(1, poly_idx)
		tok = p.token_at(idx)
		for depth > 0 {
			match tok.kind {
				.lt { depth++ }
				.gt { depth-- }
				.right_shift { depth -= 2 }
				.ge { depth-- }
				.eof { return false }
				else {}
			}
			idx = p.peek_over_index(1, idx)
			tok = p.token_at(idx)
		}
	}
	return tok.kind == .lcbr
}

// finish_fixed_array_init_expr parses the trailing `<type>{<exprs|init:>}` part of `[<length expr>]<Type>{...}`.
fn (p &Parser) finish_fixed_array_init_expr(start_pos w.Pos, size_expr ast.ExprId) ast.ExprId {
	p.expect(.rsbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected "]" closing fixed-size array type: ${err.msg()}'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	value_pos := p.cur().pos
	value_type := p.type()
	if p.types_reg.is_unknown(value_type) {
		return p.error_expr('(${@code.file}:${@code.line}) expected a known element type for fixed-size array'@error,
			pos: p.cur().pos
		)
	}
	if !p.check_array_value_type(value_type, value_pos) {
		return p.code_ast.make_expr(ast.Expr{kind: .error_expr, pos: value_pos})
	}
	p.expect(.lcbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse fixed-size array initializer: ${err.msg()}'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	exprs := []ast.ExprId{@allocator: p.code_ast.allocator}
	init_expr := ast.c_nothing
	if !p.check(.rcbr) {
		// `[<length expr>]<Type>{<key>: <expr>}` only accepts `init:`; any other key is an error.
		if p.cur_kind() == .ident && p.peek_kind(1) == .colon {
			key_tok :: p.cur()
			p.next() // ident
			p.next() // colon
			init_expr = p.expr(.lowest)
			if key_tok.lexeme != w.c_array_init_key {
				p.code_ast.error_at('fixed-size array initializer does not accept `${key_tok.lexeme}:` key'@error, start_pos.extend(key_tok.pos))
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
		return p.error_expr('(${@code.file}:${@code.line}) expected "}" closing fixed-size array initializer, got "${p.cur_kind()}"'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  start_pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				tid:      p.make_fixed_array_type(size_expr, value_type)
				init_id:  init_expr
				len_id:   size_expr
				is_fixed: true
				exprs:    exprs
			}
		}
	})
}

pub fn (p &Parser) map_init_expr() ast.ExprId {
	start_pos := p.cur().pos
	p.expect(.hash) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse map init expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}

	// Key/value types are inferred by cat from `kv_exprs[0]` during `resolve_types`.
	// For `#[K]V{}` (empty map) the parser sets them via `p.type()` below.
	key_type := p.types_reg.tid_unknown()
	value_type := p.types_reg.tid_unknown()
	kv_exprs := []ast.KeyValue{@allocator: p.code_ast.allocator}
	alloc_expr := ast.c_nothing

	// #{...}
	if p.match(.lcbr) {
		if p.cur_kind() != .rcbr {
			for !p.done() {
				kv_tok_start := p.cur()
				key_expr :: p.expr(.lowest)
				p.expect(.colon) or {
					return p.error_expr('(${@code.file}:${@code.line}) could not parse map key/value pair expression: ${err.msg()}'@error,
						pos: kv_tok_start.pos.extend(p.cur().pos)
					)
				}

				value_expr :: p.expr(.lowest)
				kv_exprs << ast.KeyValue{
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
				if p.cur_kind() != .rcbr && p.cur().pos.line > p.prev().pos.line {
					continue
				}
				break
			}
		} else {
			return p.error_expr('(${@code.file}:${@code.line}) initialization of empty maps are not allowed. Use #[<type>]<type>{} instead'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}
		if p.cur_kind() != .rcbr {
			return p.error_expr('(${@code.file}:${@code.line}) expected "}" but got "${p.cur_kind()}" at end of map init expression.'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}
	} else if p.match(.lsbr) {
		// #[<type>]<type>{...}
		key_type = p.type()
		p.expect(.rsbr) or {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse empty map type expression: ${err.msg()}'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}
		value_type = p.type()
		p.expect(.lcbr) or {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse start of empty map init expression: ${err.msg()}'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}

		// `#[K]V{@allocator: <expr>}` - only `@allocator:` is accepted
		for !p.check(.rcbr) && !p.done() {
			is_at_key :: p.cur_kind() == .at && p.peek_kind(1) == .ident
			if is_at_key {
				p.next() // consume `@`
			}
			if p.cur_kind() != .ident || p.peek_kind(1) != .colon {
				return p.error_expr('(${@code.file}:${@code.line}) explicit "#[K]V{}" map init expects `${w.c_at_allocator_key}: <expr>` or an empty `{}`; got "${p.cur_kind()}"'@error,
					pos: start_pos.extend(p.cur().pos)
				)
			}
			key_tok :: p.cur()
			key :: if is_at_key { '@${key_tok.lexeme}'@(p.allocator) } else { key_tok.lexeme }
			p.next() // ident
			p.next() // colon
			value :: p.expr(.lowest)
			if key == w.c_at_allocator_key {
				alloc_expr = value
			} else {
				p.code_ast.error_at('explicit "#[K]V{}" map init only accepts `${w.c_at_allocator_key}:` (not `${key}:`)'@error, start_pos.extend(key_tok.pos))
			}
			if is_at_key {
				p.allocator.free(key.str)
			}
			if p.match(.comma) {
				continue
			}
			break
		}
		// NOTE: no "p.expect(.rcbr) or { ... }" here since the caller (primary_expr) does a p.next()...
		if !p.check(.rcbr) {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse end of map init expression: expected "}" got "${p.cur_kind()}"'@error,
				pos: start_pos.extend(p.cur().pos)
			)
		}
	}

	// the CAT rewrite stage desugars it (`cat/rewrite_map.w`)
	if !p.state.in_field_default {
		p.facts.stats.desugar.map_init_expr++
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .map_init
		pos:  start_pos
		data: ast.ExprData{
			map_ini: ast.MapInitData{
				key_tid:   key_type
				value_tid: value_type
				alloc_id:  alloc_expr
				kvs:       kv_exprs
			}
		}
	})
}

pub fn comp_time_expr(p &Parser) ast.ExprId {
	p.expect(.dollar) or {
		return p.error_expr('(${@code.file}:${@code.line}) parsing compile time expression failed: ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	tok :: p.cur()
	start_pos := tok.pos

	p.expect(.ident) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse identifier of compile time expression: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	ident :: tok.lexeme

	// $if in expression position: `x :: $if flag { a } $else { b }`
	if ident == w.c_keyword_if_ident {
		p.facts.stats.comptime.if_expr++
		inner := p.comptime_if_expr(true)
		return p.code_ast.make_expr(ast.Expr{
			kind: .comptime_expr
			pos:  start_pos
			data: ast.ExprData{
				ct: ast.ComptimeExprData{ct_ident: .if, left: inner}
			}
		})
	}

	// `$returned` (no operand) is desugared by CAT to the variable a given function is returning *inside* `defer {}` ...
	if ident == 'returned' {
		if p.mode == .fmt {
			return p.code_ast.make_expr(ast.Expr{
				kind: .comptime_expr
				pos:  start_pos
				data: ast.ExprData{
					ct: ast.ComptimeExprData{
						ct_ident: .returned
						left:     ast.c_nothing
					}
				}
			})
		}
		if !p.state.in_defer {
			return p.error_expr('(${@code.file}:${@code.line}) `\$returned` is only allowed inside `defer` blocks'@error,
				pos: start_pos
			)
		}
		p.state.defer_uses_returned = true
		return p.code_ast.make_expr(ast.Expr{
			kind: .ident
			pos:  start_pos
			data: ast.ExprData{
				ident: ast.IdentData{
					value:    w.c_defer_returned_ident
					scope_id: p.facts.cur_scope_id()
				}
			}
		})
	}

	// `$typeof(<type>)` parses its `( ... )` operand explicitly so member access
	// (e.g. `$typeof(T).fields`) binds outside the CompTimeExpr node
	if ident == 'typeof' {
		// `$typeof(&T)` / `$typeof([N]T)` / `$typeof(#[K]V)` / `$typeof(T.<...>)` carry a
		// parsed type, like `$sizeof`
		is_poly_arg :: (p.peek_kind(1) == .ident && p.peek_kind(2) == .dot && p.peek_kind(3) == .lt) || (p.peek_kind(1) == .amp && p.typeof_amp_is_type()) || p.peek_kind(1) == .lsbr || p.peek_kind(1) == .hash
		p.expect(.lpar) or {
			return p.error_expr('(${@code.file}:${@code.line}) `\$typeof` expects `\$typeof(<type>)`'@error,
				pos: start_pos
			)
		}
		poly_arg := []types.TypeId{cap: 1, @allocator: p.code_ast.allocator}
		if is_poly_arg {
			poly_arg << p.type()
		}
		inner :: if is_poly_arg { ast.c_nothing } else { p.expr(.lowest) }
		p.expect(.rpar) or {
			return p.error_expr('(${@code.file}:${@code.line}) expected `)` to close `\$typeof(`'@error,
				pos: p.cur().pos
			)
		}
		p.facts.stats.comptime.typeof_expr++
		if p.state.depth > 0 && p.state.decl_stack.len > 0 {
			decl_data := p.state.decl_stack.pop()
			p.state.decl_stack << DeclData{
				ident: decl_data.ident
				hints: decl_data.hints.clear(.compile_time_const)
			}
		}
		return p.code_ast.make_expr(ast.Expr{
			kind: .comptime_expr
			pos:  start_pos
			data: ast.ExprData{
				ct: ast.ComptimeExprData{
					ct_ident:  .typeof
					left:      inner
					poly_args: poly_arg
				}
			}
		})
	}
	if ident == 'for' {
		return p.error_expr('(${@code.file}:${@code.line}) `\$for` is a statement, it can not be used as an expression'@error,
			pos: start_pos
		)
	}

	// for the compiler intrinsic `$to.<T>(<ptr>)` (desugars to `*&T(<ptr>)`)
	if ident == 'to' {
		return p.comptime_to_expr(start_pos)
	}

	if ident == 'run' {
		// the host's counter contract: the parser counts, the CAT fold decrements
		// (`cat/comptime_run.w comptime_expr_run`)
		p.facts.stats.comptime.run_expr++
	}
	compile_time_ident :ast.CompileTimeIdent: match ident {
		'run' { .run }
		'system_library' { .system_library }
		'library' { .library }
		'sizeof' { .sizeof }
		'offsetof' { .offsetof }
		else {
			return p.error_expr('(${@code.file}:${@code.line}) unsupported compile time expression type "${ident}"'@error,
				pos: start_pos
			)
		}
	}

	// `$sizeof(&T)` / `$sizeof([N]T)` / `$sizeof(T.<...>)`
	is_poly_operand :: p.peek_kind(1) == .ident && p.peek_kind(2) == .dot && p.peek_kind(3) == .lt
	if compile_time_ident == .sizeof && p.check(.lpar)
		&& (is_poly_operand || p.peek_kind(1) in [2]token.Kind{.amp, .lsbr}) {
		p.next() // consume `(`
		type :: p.type()
		p.expect(.rpar) or {
			return p.error_expr('(${@code.file}:${@code.line}) expected `)` to close `\$sizeof(`'@error,
				pos: p.cur().pos
			)
		}
		p.facts.stats.comptime.sizeof_expr++
		if p.state.depth > 0 && p.state.decl_stack.len > 0 {
			decl_data := p.state.decl_stack.pop()
			p.state.decl_stack << DeclData{
				ident: decl_data.ident
				hints: decl_data.hints.clear(.compile_time_const)
			}
		}
		poly_args := []types.TypeId{cap: 1, @allocator: p.code_ast.allocator}
		poly_args << type
		return p.code_ast.make_expr(ast.Expr{
			kind: .comptime_expr
			pos:  start_pos
			data: ast.ExprData{
				ct: ast.ComptimeExprData{
					ct_ident:  .sizeof
					left:      ast.c_nothing
					poly_args: poly_args
				}
			}
		})
	}

	// Use higher binding power for $sizeof, $offsetof, ... so that `$sizeof(int) + x` doesn't consume `+ x` as part of sizeof's inner expression.
	bp := if compile_time_ident in [2]ast.CompileTimeIdent{.sizeof, .offsetof} {
		token.Precedence.call
	} else {
		.ltgt
	}
	expr := p.expr(bp)
	if compile_time_ident == .run {
		run_kind := p.code_ast.expr_kind(expr)
		if run_kind != .call && run_kind != .error_expr {
			return p.error_expr('(${@code.file}:${@code.line}) `\$run` expects a call, like `\$run f()`'@error,
				pos: start_pos.extend(p.code_ast.expr(expr).pos)
			)
		}
	}

	if compile_time_ident == .system_library {
		p.facts.stats.comptime.system_library_expr++
	} else if compile_time_ident == .library {
		p.facts.stats.comptime.library_expr++
	} else if compile_time_ident == .sizeof {
		p.facts.stats.comptime.sizeof_expr++
	} else if compile_time_ident == .offsetof {
		p.facts.stats.comptime.offsetof_expr++
	}
	if p.state.depth > 0 && p.state.decl_stack.len > 0 {
		decl_data := p.state.decl_stack.pop()
		p.state.decl_stack << DeclData{
			ident: decl_data.ident
			hints: decl_data.hints.clear(.compile_time_const)
		}
	}
	return p.code_ast.make_expr(ast.Expr{
		kind: .comptime_expr
		pos:  start_pos
		data: ast.ExprData{
			ct: ast.ComptimeExprData{ct_ident: compile_time_ident, left: expr}
		}
	})
}

// comptime_to_expr parses `$to.<T>(<ptr>)` and desugars it to `*&T(<ptr>)`.
fn (p &Parser) comptime_to_expr(start_pos w.Pos) ast.ExprId {
	if !(p.cur_kind() == .dot && p.peek_kind(1) == .lt) {
		return p.error_expr('(${@code.file}:${@code.line}) `\$to` expects `\$to.<T>(<ptr>)`'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	p.next() // consume `.`
	poly_args := p.parse_poly_arg_list(p.code_ast.allocator)
	if int(poly_args.len) != 1 {
		return p.error_expr('(${@code.file}:${@code.line}) `\$to` expects exactly one type argument, got ${poly_args.len}'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	tid := poly_args[0]
	if p.types_reg.kind_of(tid) == .poly_value {
		return p.error_expr('(${@code.file}:${@code.line}) `\$to` expects a type argument, not a value'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	p.expect(.lpar) or {
		return p.error_expr('(${@code.file}:${@code.line}) `\$to` expects `\$to.<T>(<ptr>)`: ${err.msg()}'@error,
			pos: start_pos.extend(p.cur().pos)
		)
	}
	inner :: p.expr(.lowest)
	p.expect(.rpar) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected `)` to close `\$to.<T>(`: ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}
	pos := start_pos.extend(p.cur().pos)
	if p.mode == .fmt {
		return p.code_ast.make_expr(ast.Expr{
			kind: .comptime_expr
			pos:  pos
			data: ast.ExprData{
				ct: ast.ComptimeExprData{
					ct_ident:  .to
					left:      inner
					poly_args: poly_args
				}
			}
		})
	}
	poly_args.free() // `$to` desugars to a cast, the list carried only `tid`
	cast :: p.code_ast.make_expr(ast.Expr{
		kind: .cast_expr
		pos:  pos
		data: ast.ExprData{
			group: ast.GroupData{
				left: inner
				tid:  p.types_reg.with_refs(tid, p.types_reg.refs(tid) + 1)
			}
		}
	})
	return p.code_ast.make_expr(ast.Expr{
		kind: .prefix
		pos:  pos
		data: ast.ExprData{
			prefix: ast.PrefixData{
				operator: token.make(.star, '*', pos)
				right:    cast
			}
		}
	})
}

// typeof_amp_is_type returns `true` if the `&...` operand of `$typeof(` is a type (`&T`, `&int`), `false` for a value (`$typeof(&n)`).
fn (p &Parser) typeof_amp_is_type() bool {
	i := i8(1)
	for p.peek(i).kind == .amp {
		i++
	}
	tok :: p.peek(i)
	if tok.kind != .ident {
		return true
	}
	return w.is_type_ident(tok.lexeme) || w.is_primitive_type_ident(tok.lexeme)
}
