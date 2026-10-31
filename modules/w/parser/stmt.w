// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.token
$import w.types

pub fn (p &Parser) stmt() ast.StmtId {
	start_pos := p.cur().pos
	keep := p.state.keep_prelude
	p.state.keep_prelude = false
	mark := p.state.prelude.len
	stmt_id := p.stmt_no_prelude()
	if p.mode == .fmt {
		p.code_ast.stmt_end_lines[stmt_id] = p.prev().pos.line
	}
	if keep || p.state.prelude.len == mark {
		return stmt_id
	}
	body := p.state.prelude.slice_clone(mark, p.state.prelude.len, p.code_ast.allocator)
	for p.state.prelude.len > mark {
		p.state.prelude.delete(p.state.prelude.len - 1)
	}
	st := p.code_ast.stmt(stmt_id)
	// `select` statement need no value
	if !(st.kind == .expr_stmt && (p.state.select_values[int(st.data.es.expr)] or { false })) {
		body << stmt_id
	}
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .block
		pos:  start_pos
		data: ast.StmtData{
			block: ast.BlockData{
				body:      body
				is_scoped: false
				scope_id:  p.facts.cur_scope_id()
			}
		}
	})
}

fn (p &Parser) stmt_no_prelude() ast.StmtId {
	tok := p.cur()

	// Attribute `@[<ident>(: <expr>;)]` checks
	if tok.kind == .at && p.peek_kind(1) == .lsbr {
		attr_start_pos := tok.pos
		for tok.kind == .at && p.peek_kind(1) == .lsbr {
			p.attributes() or {
				return p.error_stmt('(${@code.file}:${@code.line}) ${err.msg()}'@error, pos: attr_start_pos)
			}
			tok = p.cur()
		}
		// `pub` can be between attributes and declaration (`@[params] pub struct`)
		decl_kind := if tok.kind == .key_pub { p.peek_kind(1) } else { tok.kind }
		if decl_kind !in [4]token.Kind{.key_struct, .key_union, .key_enum, .key_fn} {
			attr_idents := p.state.attributes.collect_idents(p.allocator)
			idents := attr_idents.join(', ', p.allocator)
			attr_idents.free()
			p.state.attributes.clear()
			return p.error_stmt('(${@code.file}:${@code.line}) attribute(s) "${idents}" can currently only precede `struct`, `union`, `enum` or `fn` declarations, got `${tok.kind}`'@error,
				pos: attr_start_pos
			)
		}
		if decl_kind == .key_union && p.state.attributes.has(w.c_attr_params) {
			p.state.attributes.clear()
			return p.error_stmt('(${@code.file}:${@code.line}) `@[params]` is only valid on `struct` declarations, not `union`'@error,
				pos: attr_start_pos
			)
		}
	}

	// `pub` access marker "used" via `take_is_pub()`
	if tok.kind == .key_pub {
		if p.state.in_fn_body {
			return p.error_stmt('(${@code.file}:${@code.line}) `pub` is only allowed on top-level (module scope) declarations'@error,
				pos: tok.pos
			)
		}
		p.next() // consume `pub`
		tok = p.cur()
		is_pub_decl := tok.kind == .ident && p.peek_kind(1) in [3]token.Kind{.decl_assign, .colon_colon, .colon}
		valid_after_pub := is_pub_decl || tok.kind in [5]token.Kind{.key_fn, .key_struct, .key_union, .key_enum, .key_alias}
		if !valid_after_pub {
			return p.error_stmt('(${@code.file}:${@code.line}) `pub` must precede a `fn`, `struct`, `union`, `enum`, `alias` or `::`/`:=` declaration, got `${tok.kind}`'@error,
				pos: tok.pos
			)
		}
		p.state.is_pub = true
	}

	match tok.kind {
		.key_assert {
			return p.assert_stmt()
		}
		.ident {
			peek_kind := p.peek_kind(1)

			// `<label>: for ...`
			if peek_kind == .colon && p.peek_kind(2) == .key_for {
				return p.labeled_for_stmt()
			}
			// ident := / :: / :<type>= / :<type>:
			if peek_kind in [3]token.Kind{.decl_assign, .colon_colon, .colon} {
				return p.decl_stmt()
			}
			return p.expr_stmt(tok.pos)
		}
		.lcbr {
			return p.block_stmt()
		}
		.semicolon {
			return p.semicolon_stmt()
		}
		.key_if {
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .expr_stmt
				pos:  tok.pos
				data: ast.StmtData{
					es: ast.ExprStmtData{expr: p.if_expr(false)}
				}
			})
		}
		.key_fn {
			return p.fn_decl()
		}
		.key_struct {
			return p.struct_decl_stmt()
		}
		.key_union {
			return p.union_decl_stmt()
		}
		.key_enum {
			return p.enum_decl_stmt()
		}
		.key_alias {
			return p.alias_decl_stmt()
		}
		.key_for {
			return p.for_stmt()
		}
		.key_break {
			return p.break_stmt()
		}
		.key_continue {
			return p.continue_stmt()
		}
		.key_return {
			return p.return_stmt()
		}
		.key_match {
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .expr_stmt
				pos:  tok.pos
				data: ast.StmtData{
					es: ast.ExprStmtData{expr: p.match_expr(false)}
				}
			})
		}
		.key_push_context {
			return p.context_push_stmt()
		}
		.key_defer {
			return p.defer_stmt()
		}
		.key_context {
			// `context` in statement position is an expression (e.g. `context.field = value`)
			return p.expr_stmt(tok.pos)
		}
		.dollar {
			return p.comp_time_stmt()
		}
		else {
			// If nothing found above assume an expression statement
			return p.expr_stmt(tok.pos)
		}
	}
}

// expr_stmt wraps `p.expr(.lowest)` in an `ExprStmt` statement.
fn (p &Parser) expr_stmt(pos w.Pos) ast.StmtId {
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .expr_stmt
		pos:  pos
		data: ast.StmtData{
			es: ast.ExprStmtData{expr: p.expr(.lowest)}
		}
	})
}

// attributes parses trailing struct params ("named arguments") like: `@[<ident>(: <expr>)(; <ident>(: <expr>))*]`.
fn (p &Parser) attributes() ! {
	p.expect(.at)!
	p.expect(.lsbr)!
	for !p.done() {
		ident_tok := p.cur()
		p.expect(.ident) or { return error('expected attribute identifier: ${err.msg()}'@error) }
		value_expr := ast.c_nothing
		if p.match(.colon) {
			value_expr = p.expr(.lowest)
		}
		slot := -1
		for i in 0..p.state.attributes.len {
			if p.state.attributes[i].ident == '' {
				slot = i
				break
			}
		}
		if slot == -1 {
			return error('too many attributes. Use max ${p.state.attributes.len} per declaration'@error)
		}
		p.state.attributes[slot] = ast.Attribute{
			ident: ident_tok.lexeme
			value: value_expr
		}
		if p.match(.semicolon) {
			continue
		}
		break
	}
	p.expect(.rsbr) or { return error('expected "]" at end of attribute block: ${err.msg()}'@error) }
}

// take_attributes returns and clears `p.state.attributes`.
@[inline]
fn (p &Parser) take_attributes() [4]ast.Attribute {
	out := p.state.attributes
	p.state.attributes.clear()
	return out
}

@[inline]
fn (p &Parser) take_is_pub() bool {
	out := p.state.is_pub
	p.state.is_pub = false
	return out
}

fn (p &Parser) is_type_ident(ident string) bool {
	if w.is_type_ident(ident) {
		return true
	}
	for _, t in p.declared_type_idents {
		if t == ident {
			return true
		}
	}
	return p.is_foreign_type(ident)
}

// is_foreign_type returns `true` if `ident` was declared `@[foreign: <lib>]` or `@[typedef]`.
fn (p &Parser) is_foreign_type(ident string) bool {
	for _, t in p.foreign_type_names {
		if t == ident {
			return true
		}
	}
	return false
}

// register_foreign_type registers a type `ident` for `@[foreign: <lib>]`, `@[typedef]`, used for C interop.
fn (p &Parser) register_foreign_type(ident string) {
	has_marker := false
	for i in 0..p.state.attributes.len {
		a := p.state.attributes[i]
		if a.ident == w.c_attr_foreign || a.ident == w.c_attr_typedef {
			has_marker = true
			break
		}
	}
	if !has_marker {
		return
	}
	if !p.is_foreign_type(ident) {
		p.foreign_type_names << ident
	}
}

// register_declared_type registers `ident` as a declared type name.
fn (p &Parser) register_declared_type(ident string) {
	if w.is_type_ident(ident) {
		// `is_type_ident` knows it without the list
		return
	}
	for _, t in p.declared_type_idents {
		if t == ident {
			return
		}
	}
	p.declared_type_idents << ident
}

pub fn (p &Parser) is_import(name string) bool {
	for _, imp in p.imports {
		if imp == name {
			return true
		}
	}
	return false
}

@[params]
pub struct BlockStmtConfig {
	is_scoped bool = true // == false; will act as a collection of statements, useful for reuse
}

// block_stmt parses code like `{ ... }`.
pub fn (p &Parser) block_stmt(config BlockStmtConfig) ast.StmtId {
	start_pos := p.cur().pos
	p.expect(.lcbr) or {
		return p.error_stmt('(${@code.file}:${@code.line}) error parsing start of block statement ${err.msg()}'@error,
			pos: start_pos
		)
	}
	if config.is_scoped {
		p.state.anonymous++
		p.facts.scope_enter(p.facts.intern('#${p.state.anonymous}'@(p.facts.allocator)))
	}
	defer {
		if config.is_scoped {
			p.facts.scope_leave()
		}
	}
	scope_id := p.facts.cur_scope_id()

	// return early on empty body
	rcbr_pos := p.cur().pos
	if p.match(.rcbr) {
		return p.code_ast.make_stmt(ast.Stmt{
			kind: .block
			pos:  start_pos.extend(rcbr_pos)
			data: ast.StmtData{
				block: ast.BlockData{
					is_scoped: config.is_scoped
					scope_id:  scope_id
				}
			}
		})
	}
	body := []ast.StmtId{cap: 8, @allocator: p.code_ast.allocator}
	has_return := false
	is_unreachable_reported := false
	for !p.done() {
		body << p.stmt()
		// `return 1; x :: 2`
		stmt := p.code_ast.stmt(body[int(body.len) - 1])
		if has_return && !is_unreachable_reported && stmt.kind != .semicolon {
			p.errors << w.make_error(.parser, 'unreachable code',
				pos:     stmt.pos
				details: w.Details{
					text: 'a `return` before it in the same block always returns first'
				}
			)
			is_unreachable_reported = true
		}
		if stmt.kind == .return_stmt {
			has_return = true
		}
		end_pos := p.cur().pos
		if p.match(.rcbr) {
			if int(body.len) > 0 {
				last_stmt := p.code_ast.stmt(body[int(body.len) - 1])
				if last_stmt.kind == .semicolon {
					body.delete(int(body.len) - 1)
				}
			}
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .block
				pos:  start_pos.extend(end_pos)
				data: ast.StmtData{
					block: ast.BlockData{
						is_scoped: config.is_scoped
						scope_id:  scope_id
						body:      body
					}
				}
			})
		}
	}
	return p.error_stmt('(${@code.file}:${@code.line}) could not find end of block statement'@error,
		pos: start_pos
	)
}

// decl_stmt parses `x :: <expr>`, `x := <expr>`, `x :<type>: <expr>` or `x :<type>= <expr>`
pub fn (p &Parser) decl_stmt() ast.StmtId {
	is_pub := p.take_is_pub()
	ident := p.cur()
	p.expect(.ident) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse declaration statement ${err.msg()}'@error,
			pos: ident.pos
		)
	}

	// Disallow shadowing of primitive/builtin type names early.
	if w.is_builtin_type_ident(ident.lexeme) {
		return p.error_stmt('(${@code.file}:${@code.line}) shadowing of built-in types like `${ident.lexeme}` is not allowed'@error,
			pos: ident.pos
		)
	}
	tok := p.cur()
	p.expect_any(token.Kind.decl_assign, token.Kind.colon_colon, token.Kind.colon) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse declaration statement ${err.msg()}'@error,
			pos: tok.pos
		)
	}

	type_hint := types.c_tid_nothing
	is_const := tok.kind == .colon_colon
	if tok.kind == .colon {
		type_hint = p.type()
		tok_end := p.cur()
		p.expect_any(token.Kind.colon, token.Kind.assign) or {
			return p.error_stmt('(${@code.file}:${@code.line}) expected ":" or "=" after type hint in declaration statement'@error,
				pos: tok.pos.extend(tok_end.pos)
			)
		}
		if tok_end.kind == .colon {
			is_const = true
		}
	}

	scope_id := p.facts.cur_scope_id()

	hints := w.Hints.zero
	if is_const {
		hints = hints.set(.const)
	}
	hints = hints.set(.compile_time_const)
	p.state.decl_stack << DeclData{
		ident: ident.lexeme
		hints: hints
	}

	// `... $foreign <lib> '<sym>'` parses an, external, FFI symbol (function or constant).
	foreign_getter := false
	foreign_lib := ''
	foreign_symbol := ''
	is_foreign := p.at_combined_ident(.dollar, w.c_comptime_foreign_ident)
	if is_foreign {
		if type_hint == types.c_tid_nothing {
			return p.error_stmt('(${@code.file}:${@code.line}) `\$foreign` binding requires a type hint'@error,
				pos: p.cur().pos
			)
		}
		if !is_const {
			return p.error_stmt('(${@code.file}:${@code.line}) `\$foreign` binding must use `::` (const), not `:=`'@error,
				pos: p.cur().pos
			)
		}
		p.next() // $
		p.next() // foreign
		lib_tok := p.cur()
		p.expect(.ident) or {
			return p.error_stmt('(${@code.file}:${@code.line}) expected library identifier after `\$foreign`: ${err.msg()}'@error,
				pos: lib_tok.pos
			)
		}
		foreign_lib = lib_tok.lexeme
		// The `fn`` in `$foreign <lib> fn '<getter>'`
		if p.cur_kind() == .key_fn && p.cur().pos.line == lib_tok.pos.line {
			foreign_getter = true
			p.next() // fn
		}
		// `'<sym>'` is optional, defaults to the W ident.
		// NOTE: cloned, a token lexeme is a source buffer slice and `dlsym` reads a C string
		foreign_symbol = ident.lexeme.clone(p.code_ast.allocator)
		if p.cur_kind() == .string {
			sym_tok := p.cur()
			p.expect(.string) or {
				return p.error_stmt('(${@code.file}:${@code.line}) error parsing `\$foreign ${lib_tok.lexeme}` symbol literal: ${err.msg()}'@error,
					pos: sym_tok.pos
				)
			}
			foreign_symbol = parse_string_expr_value(sym_tok.lexeme, p.code_ast.allocator)
			if foreign_symbol == '' {
				return p.error_stmt('(${@code.file}:${@code.line}) `\$foreign` symbol must not be empty'@error,
					pos: sym_tok.pos
				)
			}
			if !foreign_getter && foreign_symbol == ident.lexeme {
				return p.error_stmt('(${@code.file}:${@code.line}) `\$foreign` symbol "${foreign_symbol}" matches the W identifier name. No need for the symbol (function or constant) name after the library name'@error,
					pos: sym_tok.pos
				)
			}
		} else if foreign_getter {
			return p.error_stmt('(${@code.file}:${@code.line}) `\$foreign ${lib_tok.lexeme} fn` requires an explicit symbol naming the accessor function'@error,
				pos: p.cur().pos
			)
		}
	}

	p.state.decl_stack[p.state.decl_stack.len - 1].value_token_index = p.index
	value := if is_foreign { ast.c_nothing } else { p.expr(.lowest) }

	// TODO: move to a CAT check step or via the top level graph solver... ?
	found := p.code_ast.expr_lookup_ident(value, ident.lexeme)
	if found != ast.c_nothing {
		// a := a
		fe := p.code_ast.expr(found)
		if fe.kind == .ident {
			p.state.decl_stack.pop()
			return p.error_stmt('(${@code.file}:${@code.line}) can not declare "${ident.lexeme}" since it contains itself as a value'@error,
				pos: ident.pos.extend(fe.pos)
			)
		}
	}
	// `no_arg :: fn a() {}`
	value_expr := p.code_ast.expr(value)
	if value_expr.kind == .fn_expr && !p.code_ast.fn_data(value_expr).is_anonymous
		&& p.code_ast.fn_data(value_expr).value != ident.lexeme {
		p.errors << w.make_error(.parser, 'fn literal named `${p.code_ast.fn_data(value_expr).value}` is declared as `${ident.lexeme}`'@error,
			pos:     value_expr.pos
			details: w.Details{
				text: 'either remove the name or use `${ident.lexeme}` for both idents: `${ident.lexeme} :: fn ${ident.lexeme}() { ... }`'@error
			}
		)
	}

	decl_data := p.state.decl_stack.pop()
	if !is_foreign && !p.code_ast.can_be_used_at_compile_time(value) {
		decl_data.hints = decl_data.hints.clear(.compile_time_const)
	}

	if is_pub && is_foreign {
		return p.error_stmt('(${@code.file}:${@code.line}) `\$foreign` declarations can not be `pub`. Wrap them in a W function'@error,
			pos: ident.pos
		)
	}

	return p.code_ast.make_stmt(ast.Stmt{
		kind: .decl
		pos:  ident.pos
		data: ast.StmtData{
			decl: ast.DeclData{
				ident:          ident.lexeme
				scope_id:       scope_id
				value:          value
				hints:          decl_data.hints
				type_hint_tid:  type_hint
				foreign_getter: foreign_getter
				foreign_lib:    foreign_lib
				foreign_symbol: foreign_symbol
				is_pub:         is_pub
			}
		}
	})
}

// assert_stmt parses `assert <expr>, <expr>`
pub fn (p &Parser) assert_stmt() ast.StmtId {
	start_pos := p.cur().pos
	p.expect(.key_assert) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse assert statement ${err.msg()}'@error,
			pos: start_pos
		)
	}
	expr_start := p.index
	expr := p.expr(.lowest)
	expr_end := p.index
	message := ast.c_nothing
	if p.cur_kind() == .comma {
		p.next()
		message = p.expr(.lowest)
	}
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .assert_stmt
		pos:  start_pos
		data: ast.StmtData{
			es: p.assert_info(expr, message, p.assert_source(expr_start, expr_end))
		}
	})
}

// if_expr parses `if <expr> <{block stmt}> [else if <expr> <{block stmt}>]* [else <{block stmt}>]`
pub fn (p &Parser) if_expr(is_expr bool) ast.ExprId {
	start_pos := p.cur().pos
	p.expect(.key_if) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse if expression ${err.msg()}'@error,
			pos: start_pos
		)
	}

	// Option/result unwrap: `if x := f() { /* x is the unwrapped value */ }`
	unwrap_ident := ''
	if p.cur_kind() == .ident && p.peek_kind(1) == .decl_assign {
		unwrap_ident = p.cur().lexeme
		p.next() // consume the unwrap identifier
		p.next() // consume `:=`
	}
	condition := p.expr(.lowest)
	if unwrap_ident != '' {
		p.chan_guard_pop(condition)
	}

	body_stmt := p.block_stmt()

	elseif := []ast.ElseIf{@allocator: p.code_ast.allocator}
	for !p.done() && p.cur_kind() == .key_else && p.peek_kind(1) == .key_if {
		elseif_pos := p.cur().pos
		p.expect(.key_else) or {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse else in else if expression ${err.msg()}'@error,
				pos: elseif_pos
			)
		}
		p.expect(.key_if) or {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse if in else if expression ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}

		elseif_condition := p.expr(.lowest)
		elseif_body := p.block_stmt()

		elseif << ast.ElseIf{
			pos:  elseif_pos
			cond: elseif_condition
			body: elseif_body
		}
	}

	else_stmt := ast.c_nothing
	if p.match(.key_else) {
		else_stmt = p.block_stmt()
	}

	return p.code_ast.make_expr(ast.Expr{
		kind: .if_expr
		pos:  start_pos
		data: ast.ExprData{
			if: ast.IfExprData{
				is_expr:      is_expr
				cond:         condition
				body:         body_stmt
				else_id:      else_stmt
				unwrap_ident: unwrap_ident
				elseif:       elseif
			}
		}
	})
}

// match_expr parses `match <expr> { <case_expr> { <body> } ... [else { <body> }] }`
// and desugars to `IfExpr` with match_expr set.
pub fn (p &Parser) match_expr(is_expr bool) ast.ExprId {
	start_pos := p.cur().pos
	p.expect(.key_match) or {
		return p.error_expr('(${@code.file}:${@code.line}) could not parse match expression ${err.msg()}'@error,
			pos: start_pos
		)
	}

	match_expr_id := p.expr(.lowest)

	p.expect(.lcbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected "{" after match expression ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	// Parse first case
	if p.cur_kind() == .rcbr || p.cur_kind() == .key_else {
		return p.error_expr('(${@code.file}:${@code.line}) match expression must have at least one case'@error,
			pos: p.cur().pos
		)
	}

	first_cond := p.match_case_cond(match_expr_id)
	case_expr_body := p.block_stmt()

	// Parse remaining cases as else-if branches
	elseif := []ast.ElseIf{@allocator: p.code_ast.allocator}
	for !p.done() && p.cur_kind() != .rcbr && p.cur_kind() != .key_else {
		elseif_pos := p.cur().pos
		elseif_cond := p.match_case_cond(match_expr_id)
		elseif_body := p.block_stmt()

		elseif << ast.ElseIf{
			pos:  elseif_pos
			cond: elseif_cond
			body: elseif_body
		}
	}

	// Parse optional else branch
	else_stmt := ast.c_nothing
	if p.match(.key_else) {
		else_stmt = p.block_stmt()
	}

	p.expect(.rcbr) or {
		return p.error_expr('(${@code.file}:${@code.line}) expected "}" to close match expression ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	return p.code_ast.make_expr(ast.Expr{
		kind: .if_expr
		pos:  start_pos
		data: ast.ExprData{
			if: ast.IfExprData{
				is_expr:    is_expr
				match_expr: match_expr_id
				cond:       first_cond
				body:       case_expr_body
				else_id:    else_stmt
				elseif:     elseif
			}
		}
	})
}

fn (p &Parser) match_case_cond(match_expr ast.ExprId) ast.ExprId {
	cond := ast.c_nothing
	for !p.done() {
		val_pos := p.cur().pos
		val := p.expr(.lowest)
		cmp := p.code_ast.make_expr(ast.Expr{
			kind: .infix
			pos:  val_pos
			data: ast.ExprData{
				infix: ast.InfixData{
					left:     match_expr
					right:    val
					operator: token.make(.eq, '==', val_pos)
				}
			}
		})
		cond = if cond == ast.c_nothing {
			cmp
		} else {
			p.code_ast.make_expr(ast.Expr{
				kind: .infix
				pos:  val_pos
				data: ast.ExprData{
					infix: ast.InfixData{
						left:     cond
						right:    cmp
						operator: token.make(.or, '||', val_pos)
					}
				}
			})
		}
		if !p.match(.comma) {
			break
		}
	}
	return cond
}

// comptime_if_expr parses `<cond> { ... } $else { ... }` after `$if` has been consumed.
pub fn (p &Parser) comptime_if_expr(is_expr bool) ast.ExprId {
	start_pos := p.cur().pos

	condition := p.expr(.lowest)
	body_stmt := p.block_stmt()

	elseif := []ast.ElseIf{@allocator: p.code_ast.allocator}
	else_stmt := ast.c_nothing
	for !p.done() && p.at_combined_ident(.dollar, w.c_keyword_else_ident) {
		elseif_pos := p.cur().pos
		p.expect(.dollar) or {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse \$ in `\$else`: ${err.msg()}'@error,
				pos: elseif_pos
			)
		}
		p.expect(.ident) or {
			return p.error_expr('(${@code.file}:${@code.line}) could not parse else in `\$else`: ${err.msg()}'@error,
				pos: elseif_pos
			)
		}

		if p.at_combined_ident(.dollar, w.c_keyword_if_ident) {
			p.expect(.dollar) or {
				return p.error_expr('(${@code.file}:${@code.line}) could not parse \$ in `\$else \$if`: ${err.msg()}'@error,
					pos: p.cur().pos
				)
			}
			p.expect(.ident) or {
				return p.error_expr('(${@code.file}:${@code.line}) could not parse if in `\$else \$if`: ${err.msg()}'@error,
					pos: p.cur().pos
				)
			}
			elseif << ast.ElseIf{
				pos:  elseif_pos
				cond: p.expr(.lowest)
				body: p.block_stmt()
			}
		} else if p.cur_kind() == .key_if {
			return p.error_expr('unexpected `if` after `\$else`, did you mean `\$else \$if`?',
				pos: p.cur().pos
			)
		} else {
			else_stmt = p.block_stmt()
			break
		}
	}

	if p.cur_kind() == .key_else {
		return p.error_expr('unexpected `else` after `\$if` body, did you mean `\$else`?',
			pos: p.cur().pos
		)
	}

	return p.code_ast.make_expr(ast.Expr{
		kind: .if_expr
		pos:  start_pos
		data: ast.ExprData{
			if: ast.IfExprData{
				is_expr: is_expr
				cond:    condition
				body:    body_stmt
				else_id: else_stmt
				elseif:  elseif
			}
		}
	})
}

// comptime_if_stmt wraps comptime_if_expr as a statement.
pub fn (p &Parser) comptime_if_stmt() ast.StmtId {
	start_pos := p.cur().pos
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .expr_stmt
		pos:  start_pos
		data: ast.StmtData{
			es: ast.ExprStmtData{expr: p.comptime_if_expr(false)}
		}
	})
}

// for_stmt parses `for (<expr>); (<expr>); (<expr>) <{block stmt}>`
pub fn (p &Parser) for_stmt() ast.StmtId {
	start_pos := p.cur().pos
	p.expect(.key_for) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse for statement ${err.msg()}'@error,
			pos: start_pos
		)
	}

	p.state.anonymous++
	p.facts.scope_enter(p.facts.intern('for#${p.state.anonymous}'@(p.facts.allocator)))
	defer {
		p.facts.scope_leave()
	}

	// `for <ident> in <start>..<end> { <body> }`  (range)
	// `for <ident> in <iterable> { <body> }`  (array)
	// `for <ident>, <ident> in <iterable> { <body> }`  (array with index)
	is_for_in := p.cur_kind() == .ident && p.peek_kind(1) in [2]token.Kind{.key_in, .comma}
	if is_for_in {
		first_tok := p.cur()
		p.expect(.ident) or {
			return p.error_stmt('(${@code.file}:${@code.line}) could not parse for-in ident: ${err.msg()}'@error,
				pos: first_tok.pos
			)
		}
		key_ident := ''
		val_ident := first_tok.lexeme
		if p.cur_kind() == .comma {
			p.expect(.comma) or {
				return p.error_stmt('(${@code.file}:${@code.line}) expected `,` in for-in idents: ${err.msg()}'@error,
					pos: p.cur().pos
				)
			}
			second_tok := p.cur()
			p.expect(.ident) or {
				return p.error_stmt('(${@code.file}:${@code.line}) expected value ident after `,` in for-in: ${err.msg()}'@error,
					pos: second_tok.pos
				)
			}
			key_ident = first_tok.lexeme
			val_ident = second_tok.lexeme
		}
		p.expect(.key_in) or {
			return p.error_stmt('(${@code.file}:${@code.line}) expected `in` in for-in: ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}
		start_expr := p.expr(.lowest)
		if p.cur_kind() == .dot_dot {
			if key_ident != '' {
				return p.error_stmt('index variable is not allowed with range `for`',
					pos: first_tok.pos
				)
			}
			p.expect(.dot_dot) or {
				return p.error_stmt('(${@code.file}:${@code.line}) expected `..` in for-in range: ${err.msg()}'@error,
					pos: p.cur().pos
				)
			}
			end_expr := p.expr(.lowest)
			body_stmt := p.block_stmt(is_scoped: false)
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .for_stmt
				pos:  start_pos
				data: ast.StmtData{
					for: ast.ForData{
						cond:      start_expr
						incr:      end_expr
						stmt_body: body_stmt
						style:     .for_in_range
						ident:     val_ident
					}
				}
			})
		}
		body_stmt := p.block_stmt(is_scoped: false)
		return p.code_ast.make_stmt(ast.Stmt{
			kind: .for_stmt
			pos:  start_pos
			data: ast.StmtData{
				for: ast.ForData{
					cond:      start_expr
					stmt_body: body_stmt
					style:     .for_in_array
					ident:     val_ident
					key_ident: key_ident
				}
			}
		})
	}

	// infinite loop
	// `for <{block stmt}>`
	if p.cur_kind() == .lcbr {
		body_stmt := p.block_stmt(is_scoped: false)
		cond_expr := p.code_ast.make_expr(ast.Expr{
			kind: .basic_lit
			pos:  start_pos
			data: ast.ExprData{
				lit: ast.BasicLitData{
					lit_kind: .bool
					value:    'true'
				}
			}
		})
		return p.code_ast.make_stmt(ast.Stmt{
			kind: .for_stmt
			pos:  start_pos
			data: ast.StmtData{
				for: ast.ForData{
					cond:      cond_expr
					stmt_body: body_stmt
					style:     .while
				}
			}
		})
	}

	prelude_mark := p.state.prelude.len
	p.state.keep_prelude = true
	init := p.stmt()
	// `for select { ... } { ... }`
	prelude := p.state.prelude.slice_clone(prelude_mark, p.state.prelude.len, p.allocator)
	for p.state.prelude.len > prelude_mark {
		p.state.prelude.delete(p.state.prelude.len - 1)
	}
	if !p.match(.semicolon) {
		// `for <expr> <{block stmt}>`
		init_stmt := p.code_ast.stmt(init)
		if init_stmt.kind != .expr_stmt || p.cur_kind() != .lcbr {
			return p.error_stmt('(${@code.file}:${@code.line}) could not parse for statement *initializer* expression'@error,
				pos: p.cur().pos
			)
		}
		body_stmt := p.block_stmt(is_scoped: false)
		if prelude.len > 0 {
			return p.select_for_stmt(start_pos, prelude, init_stmt.data.es.expr, body_stmt)
		}
		cond := p.code_ast.expr(init_stmt.data.es.expr)
		if cond.kind == .if_expr {
			// `for if ... { } else { } { ... }`
			cond.data.if.is_expr = true
			p.code_ast.set_expr(init_stmt.data.es.expr, cond)
		}
		return p.code_ast.make_stmt(ast.Stmt{
			kind: .for_stmt
			pos:  start_pos
			data: ast.StmtData{
				for: ast.ForData{
					cond:      init_stmt.data.es.expr
					stmt_body: body_stmt
					style:     .while
				}
			}
		})
	}
	if prelude.len > 0 {
		return p.error_stmt('(${@code.file}:${@code.line}) `select` is not supported in the initializer of a `for` loop'@error,
			pos: start_pos
		)
	}
	cond := p.expr(.lowest)
	pos := p.cur().pos
	p.expect(.semicolon) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse for statement *condition* expression ${err.msg()}'@error,
			pos: pos
		)
	}

	incr := p.expr(.lowest)

	body_stmt := p.block_stmt(is_scoped: false)

	return p.code_ast.make_stmt(ast.Stmt{
		kind: .for_stmt
		pos:  start_pos
		data: ast.StmtData{
			for: ast.ForData{
				init:      init
				cond:      cond
				incr:      incr
				stmt_body: body_stmt
				style:     .for
			}
		}
	})
}

pub fn (p &Parser) break_stmt() ast.StmtId {
	pos := p.cur().pos
	p.expect(.key_break) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse break statement ${err.msg()}'@error,
			pos: pos
		)
	}
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .break_stmt
		pos:  pos
		data: ast.StmtData{
			scoperef: ast.ScopeRefData{
				scope_id: p.facts.cur_scope_id()
				label:    p.loop_label(pos)
			}
		}
	})
}

pub fn (p &Parser) continue_stmt() ast.StmtId {
	pos := p.cur().pos
	p.expect(.key_continue) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse continue statement ${err.msg()}'@error,
			pos: pos
		)
	}
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .continue_stmt
		pos:  pos
		data: ast.StmtData{
			scoperef: ast.ScopeRefData{
				scope_id: p.facts.cur_scope_id()
				label:    p.loop_label(pos)
			}
		}
	})
}

// loop_label parses the optional `<label>` of `break <label>` / `continue <label>` (same line as `pos`).
fn (p &Parser) loop_label(pos w.Pos) string {
	tok := p.cur()
	if tok.kind != .ident || tok.pos.line != pos.line {
		return ''
	}
	p.next()
	return tok.lexeme
}

// labeled_for_stmt parses `<label>: for ...`.
pub fn (p &Parser) labeled_for_stmt() ast.StmtId {
	label_tok := p.cur()
	p.next() // consume `<label>`
	p.next() // consume `:`
	for_id := p.for_stmt()
	for_stmt := p.code_ast.stmt(for_id)
	if for_stmt.kind == .for_stmt {
		labeled := for_stmt
		labeled.data.for.label = label_tok.lexeme
		p.code_ast.set_stmt(for_id, labeled)
	}
	return for_id
}

pub fn (p &Parser) return_stmt() ast.StmtId {
	pos := p.cur().pos
	p.expect(.key_return) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse continue statement ${err.msg()}'@error,
			pos: pos
		)
	}
	expr := ast.c_nothing
	if p.cur_kind() != .rcbr && p.cur_kind() != .eof {
		expr = p.expr(.lowest)
	}

	return p.code_ast.make_stmt(ast.Stmt{
		kind: .return_stmt
		pos:  pos
		data: ast.StmtData{
			es: ast.ExprStmtData{expr: expr}
		}
	})
}

// context_push_stmt parses `push_context { <body> }`
pub fn (p &Parser) context_push_stmt() ast.StmtId {
	pos := p.cur().pos
	p.expect(.key_push_context) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse `push_context` statement: ${err.msg()}'@error,
			pos: pos
		)
	}
	body := p.block_stmt()
	p.facts.code.has_context = true
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .context_push
		pos:  pos
		data: ast.StmtData{
			defer: ast.DeferData{stmt_body: body}
		}
	})
}

// defer_stmt parses `defer { <body> }` and `defer(fn) { <body> }`.
pub fn (p &Parser) defer_stmt() ast.StmtId {
	pos := p.cur().pos
	p.expect(.key_defer) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse `defer` statement: ${err.msg()}'@error,
			pos: pos
		)
	}
	defer_fn_mode := false
	if p.match(.lpar) {
		mode_tok := p.cur()
		// Accept either `key_fn` keyword or a bare ident equal to "fn"
		if mode_tok.kind == .key_fn || (mode_tok.kind == .ident && mode_tok.lexeme == 'fn') {
			p.next()
			defer_fn_mode = true
		} else {
			return p.error_stmt('(${@code.file}:${@code.line}) unknown `defer` mode: `${mode_tok.lexeme}`, only `defer(fn)` is allowed'@error,
				pos: mode_tok.pos
			)
		}
		p.expect(.rpar) or {
			return p.error_stmt('(${@code.file}:${@code.line}) expected ")" after `defer(fn`: ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}
	}
	saved_in_defer := p.state.in_defer
	saved_uses_returned := p.state.defer_uses_returned
	p.state.in_defer = true
	p.state.defer_uses_returned = false
	body := p.block_stmt()
	uses_returned := p.state.defer_uses_returned
	p.state.in_defer = saved_in_defer
	p.state.defer_uses_returned = saved_uses_returned
	p.facts.stats.defer.defer_stmt++
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .defer_stmt
		pos:  pos
		data: ast.StmtData{
			defer: ast.DeferData{
				stmt_body:     body
				defer_fn_mode: defer_fn_mode
				uses_returned: uses_returned
			}
		}
	})
}

// struct_decl_stmt parses `struct Name <{fields}>`
pub fn (p &Parser) struct_decl_stmt() ast.StmtId {
	return p.union_or_struct_decl_stmt(false)
}

// union_decl_stmt parses `union Name <{fields}>`
pub fn (p &Parser) union_decl_stmt() ast.StmtId {
	return p.union_or_struct_decl_stmt(true)
}

// union_or_struct_decl_stmt is the shared body of `struct_decl_stmt` and `union_decl_stmt`.
fn (p &Parser) union_or_struct_decl_stmt(is_union bool) ast.StmtId {
	is_pub := p.take_is_pub()
	start_pos := p.cur().pos
	p.expect_any(token.Kind.key_struct, token.Kind.key_union) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse struct declaration statement ${err.msg()}'@error,
			pos: start_pos
		)
	}
	ident := '<anon struct>'
	cur_tok := p.cur()
	if p.match(.ident) {
		ident = p.peek(-1).lexeme
	} else if w.is_complex_type_ident(cur_tok.lexeme) && p.match(cur_tok.kind) {
		ident = p.peek(-1).lexeme
	} else {
		return p.error_stmt('(${@code.file}:${@code.line}) anonymous structs are not supported'@error,
			pos: p.cur().pos
		)
	}
	p.register_foreign_type(ident) // `@[foreign: <lib>] struct <c_name>` for e.g. C lowercase names
	p.register_declared_type(ident)
	poly_params := p.parse_poly_param_decls() // optional `.<$N int, $T>` polymorphic parameters

	p.expect(.lcbr) or {
		return p.error_stmt('(${@code.file}:${@code.line}) error parsing start of struct declaration statement body ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	struct_attrs := p.take_attributes()

	p.state.decl_stack << DeclData{
		ident: ident
		hints: w.Hints.all
	}
	defer {
		p.state.decl_stack.delete(p.state.decl_stack.len - 1)
	}
	scope_id := p.facts.cur_scope_id()

	// empty bodied struct
	empty_rcbr := p.cur().pos
	if p.match(.rcbr) {
		return p.code_ast.make_stmt(ast.Stmt{
			kind: .struct_decl
			pos:  start_pos.extend(empty_rcbr)
			data: ast.StmtData{
				struct_decl: p.code_ast.add_struct_decl_data(ast.StructDeclData{
					ident:       ident
					scope_id:    scope_id
					is_union:    is_union
					is_pub:      is_pub
					attributes:  struct_attrs
					poly_params: poly_params
				})
			}
		})
	}

	fields := []ast.StructField{@allocator: p.code_ast.allocator}
	for !p.done() {
		field := p.struct_field_decl() or {
			return p.error_stmt('(${@code.file}:${@code.line}) could not parse struct field declaration ${err.msg()}'@error,
				pos: p.cur().pos
			)
		}
		fields << field
		rcbr := p.cur().pos
		if p.match(.rcbr) {
			decl_data := p.state.decl_stack[p.state.decl_stack.len - 1]
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .struct_decl
				pos:  start_pos.extend(rcbr)
				data: ast.StmtData{
					struct_decl: p.code_ast.add_struct_decl_data(ast.StructDeclData{
						ident:         ident
						scope_id:      scope_id
						is_union:      is_union
						is_pub:        is_pub
						struct_fields: fields
						attributes:    struct_attrs
						poly_params:   poly_params
						hints:         decl_data.hints
					})
				}
			})
		}
	}
	return p.error_stmt('(${@code.file}:${@code.line}) could not find end of struct declaration statement body'@error,
		pos: start_pos
	)
}

pub fn (p &Parser) fn_decl() ast.StmtId {
	start_pos := p.cur().pos

	is_pub := p.take_is_pub()
	attributes := p.take_attributes()

	fn_expr_id := fn_expr(p)

	fn_expr_resolved := p.code_ast.expr(fn_expr_id)
	if fn_expr_resolved.kind != .fn_expr {
		if fn_expr_resolved.kind == .error_expr {
			return p.code_ast.make_stmt(ast.Stmt{kind: .error_stmt, pos: fn_expr_resolved.pos})
		}
		return p.error_stmt('(${@code.file}:${@code.line}) expected `fn_expr` but got `${fn_expr_resolved.kind}`'@error,
			pos: start_pos
		)
	}

	if is_pub && p.code_ast.fn_data(fn_expr_resolved).foreign_lib != '' {
		return p.error_stmt('(${@code.file}:${@code.line}) `\$foreign` functions can not be `pub`. Wrap them in a W function'@error,
			pos: start_pos
		)
	}

	fn_e := fn_expr_resolved
	p.code_ast.fn_data(fn_e).is_pub = is_pub
	p.code_ast.fn_data(fn_e).attributes = attributes
	p.code_ast.set_expr(fn_expr_id, fn_e)

	// NOTE: special case when called immediately: `fn a() { return 24 }()` <- the tail "(<expr>)" is what we parse here.
	if p.check(.lpar) {
		return p.code_ast.make_stmt(ast.Stmt{
			kind: .expr_stmt
			pos:  start_pos
			data: ast.StmtData{
				es: ast.ExprStmtData{expr: call_expr(p, fn_expr_id)}
			}
		})
	}
	// `fn () { ... }` (anonymous fn never used, assigned, called)
	if p.code_ast.fn_data(fn_e).is_anonymous && !p.check(.rcbr) {
		p.errors << w.make_error(.parser, 'anonymous fn literal is never used',
			pos:     start_pos
			details: w.Details{
				text: 'either assign it `f :: fn () { ... }` or call it `fn () { ... }()`'
			}
		)
	}

	scope_id := p.facts.cur_scope_id()

	return p.code_ast.make_stmt(ast.Stmt{
		kind: .decl
		pos:  start_pos
		data: ast.StmtData{
			decl: ast.DeclData{
				ident:    p.code_ast.fn_data(fn_e).value
				scope_id: scope_id
				value:    fn_expr_id
				is_pub:   is_pub
			}
		}
	})
}

pub fn (p &Parser) struct_field_decl() !ast.StructField {
	cur := p.cur()
	start_pos := cur.pos

	// `@<ident>` field name (e.g. `context.@allocator`)
	is_at := cur.kind == .at && p.peek_kind(1) == .ident
	if is_at {
		p.next() // consume `@`
		cur = p.cur()
	}
	// NOTE: allows for keyword as struct field name(s) (e.g. `type`, `match`)
	if !(cur.kind == .ident || cur.kind.is_keyword()) {
		return error('(${@code.file}:${@code.line}) expected struct field name, got "${cur.kind}"'@error)
	}
	p.next()
	tid := p.type()

	default_value := ast.c_nothing
	if p.match(.assign) {
		p.state.in_field_default = true
		default_value = p.expr(.lowest)
		p.state.in_field_default = false
	}

	// trailing `@[...]` field attributes (`field int @[attr]`)
	for p.cur_kind() == .at && p.peek_kind(1) == .lsbr {
		p.attributes()!
	}
	field_attrs := p.take_attributes()

	p.match(.semicolon) // Allow trailing semicolons: `struct St { f1 int; f2 int }`

	return ast.StructField{
		pos:        start_pos
		ident:      if is_at { '@${cur.lexeme}'@(p.code_ast.allocator) } else { cur.lexeme }
		tid:        tid
		default_id: default_value
		attributes: field_attrs
	}
}

// enum_decl_stmt parses `enum Name [as <type>] { field [= expr] ... }`
pub fn (p &Parser) parse_poly_param_decls() []ast.PolyParamDecl {
	params := []ast.PolyParamDecl{@allocator: p.code_ast.allocator}
	if !(p.cur_kind() == .dot && p.peek_kind(1) == .lt) {
		return params
	}
	p.next() // consume `.`
	p.next() // consume `<`
	for !p.done() {
		if !p.at_poly_param() {
			p.record_error('(${@code.file}:${@code.line}) expected a `\$T` polymorphic parameter in the `.<...>` list, got "${p.cur_kind()}"'@error,
				pos: p.cur().pos
			)
			break
		}
		p.next() // consume `$`
		name := p.cur().lexeme
		p.next() // single letter ident
		tpd := ast.PolyParamDecl{
			ident: name
		}
		if p.cur_kind() !in [4]token.Kind{.comma, .gt, .right_shift, .ge} {
			tpd.is_value = true
			tpd.value_type = p.type()
		}
		params << tpd
		if p.match(.comma) {
			continue
		}
		break
	}
	p.expect_poly_arg_gt()
	return params
}

pub fn (p &Parser) enum_decl_stmt() ast.StmtId {
	is_pub := p.take_is_pub()
	start_pos := p.cur().pos
	p.expect(.key_enum) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse enum declaration statement ${err.msg()}'@error,
			pos: start_pos
		)
	}
	ident_tok := p.cur()
	if !p.match(.ident) {
		return p.error_stmt('(${@code.file}:${@code.line}) anonymous enums are not supported'@error,
			pos: p.cur().pos
		)
	}
	ident := ident_tok.lexeme
	p.register_foreign_type(ident) // `@[foreign: <lib>] enum <c_name>` for e.g. C lowercase names
	p.register_declared_type(ident)
	enum_attrs := p.take_attributes()
	poly_params := p.parse_poly_param_decls() // optional `.<$T>` polymorphic parameters

	// Parse optional `as <type>`
	as_type := types.Prim.int
	if p.match(.key_as) {
		type_pos := p.cur().pos
		type_tok := p.cur()
		if !p.match(.ident) {
			return p.error_stmt('(${@code.file}:${@code.line}) expected type after "as" in enum declaration'@error,
				pos: type_pos
			)
		}
		as_type = types.prim_from_ident(type_tok.lexeme)
		if !types.prim_is_integer(as_type) {
			return p.error_stmt('(${@code.file}:${@code.line}) enum backing type must be an integer primitive, got "${type_tok.lexeme}"'@error,
				pos: type_pos
			)
		}
	}

	p.expect(.lcbr) or {
		return p.error_stmt('(${@code.file}:${@code.line}) error parsing start of enum declaration statement body ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}
	scope_id := p.facts.cur_scope_id()

	fields := []ast.EnumFieldDecl{@allocator: p.code_ast.allocator}

	rcbr := p.cur().pos
	for !p.done() {
		rcbr = p.cur().pos
		if p.match(.rcbr) {
			break
		}

		field_pos := p.cur().pos
		// NOTE: Allow keywords in enum field names (e.g. `.nil`, `.true`, `.return`)
		if !(p.cur_kind() == .ident || p.cur_kind().is_keyword()) {
			return p.error_stmt('(${@code.file}:${@code.line}) expected enum field name'@error,
				pos: field_pos
			)
		}
		p.next()
		field_ident := p.peek(-1).lexeme
		value_expr := ast.c_nothing

		// Check for `= <value>`
		if p.match(.assign) {
			value_expr = p.expr(.lowest)
		}

		fields << ast.EnumFieldDecl{
			pos:      field_pos
			ident:    field_ident
			value_id: value_expr
		}

		p.match(.semicolon) // Allow trailing semicolons: `enum E { a; b; c }`
	}

	return p.code_ast.make_stmt(ast.Stmt{
		kind: .enum_decl
		pos:  start_pos.extend(rcbr)
		data: ast.StmtData{
			enum_decl: p.code_ast.add_enum_decl_data(ast.EnumDeclData{
				ident:       ident
				scope_id:    scope_id
				as_prim:     as_type
				is_pub:      is_pub
				enum_fields: fields
				poly_params: poly_params
				attributes:  enum_attrs
			})
		}
	})
}

// alias_decl_stmt parses `alias <Name> = <type>`.
pub fn (p &Parser) alias_decl_stmt() ast.StmtId {
	is_pub := p.take_is_pub()
	start_pos := p.cur().pos
	p.expect(.key_alias) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse alias declaration statement ${err.msg()}'@error,
			pos: start_pos
		)
	}
	ident := ''
	cur_tok := p.cur()
	if p.match(.ident) {
		ident = p.peek(-1).lexeme
	} else if w.is_complex_type_ident(cur_tok.lexeme) && p.match(cur_tok.kind) {
		ident = p.peek(-1).lexeme
	} else {
		return p.error_stmt('(${@code.file}:${@code.line}) expected identifier after `alias`'@error,
			pos: p.cur().pos
		)
	}
	p.register_declared_type(ident)

	p.expect(.assign) or {
		return p.error_stmt('(${@code.file}:${@code.line}) expected `=` after alias name in alias declaration statement ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	target_type := p.type()
	scope_id := p.facts.cur_scope_id()

	return p.code_ast.make_stmt(ast.Stmt{
		kind: .alias_decl
		pos:  start_pos
		data: ast.StmtData{
			alias_decl: ast.AliasDeclData{
				ident:      ident
				scope_id:   scope_id
				target_tid: target_type
				is_pub:     is_pub
			}
		}
	})
}

pub fn (p &Parser) semicolon_stmt() ast.StmtId {
	pos := p.cur().pos
	p.expect(.semicolon) or {
		return p.error_stmt('(${@code.file}:${@code.line}) ${err.msg()}'@error, pos: pos)
	}
	return p.code_ast.make_stmt(ast.Stmt{kind: .semicolon, pos: pos})
}

pub fn (p &Parser) comp_time_stmt() ast.StmtId {
	dollar_tok := p.cur()
	p.expect(.dollar) or {
		return p.error_stmt('(${@code.file}:${@code.line}) parsing compile time statement failed: ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}

	tok := p.cur()
	start_pos := dollar_tok.pos.extend(tok.pos)

	p.expect(.ident) or {
		return p.error_stmt('(${@code.file}:${@code.line}) could not parse identifier of compile time statement: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	ident := tok.lexeme

	match ident {
		w.c_keyword_if_ident {
			// the host's counter contract: the parser counts, the CAT pass that expands the
			// statement decrements (`cat/comptime.w comptime_top_level` / `comptime_walk_stmt`)
			p.facts.stats.comptime.if_stmt++
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .comptime_stmt
				pos:  start_pos
				data: ast.StmtData{
					ct: ast.ComptimeStmtData{
						ct_ident:  .if
						stmt_body: p.comptime_if_stmt()
						scope_id:  p.facts.cur_scope_id()
					}
				}
			})
		}
		'load', 'code' {
			ct_ident := if ident == 'load' { ast.CompileTimeIdent.load } else { ast.CompileTimeIdent.code }
			if ct_ident == .load {
				p.facts.stats.comptime.load_stmt++
			} else {
				p.facts.stats.comptime.code_stmt++
			}
			expr_id := p.expr(.lowest)
			inner := p.code_ast.make_stmt(ast.Stmt{
				kind: .expr_stmt
				pos:  p.code_ast.expr(expr_id).pos
				data: ast.StmtData{
					es: ast.ExprStmtData{expr: expr_id}
				}
			})
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .comptime_stmt
				pos:  start_pos
				data: ast.StmtData{
					ct: ast.ComptimeStmtData{
						ct_ident:  ct_ident
						stmt_body: inner
						scope_id:  p.facts.cur_scope_id()
					}
				}
			})
		}
		'import' {
			p.facts.stats.comptime.import_stmt++
			return p.import_stmt(start_pos)
		}
		'c' {
			return p.c_block_stmt(start_pos)
		}
		'test' {
			return p.test_attributes_stmt(start_pos)
		}
		'flag' {
			return p.error_stmt('(${@code.file}:${@code.line}) `\$flag` is only valid inside a `\$c <lib> { ... }` block'@error,
				pos:     start_pos
				details: w.Details{
					text: 'use `\$c <lib> { \$flag .c <text>; \$flag .ld <text>; #include <...> }` instead'
				}
			)
		}
		'sizeof', 'offsetof', 'typeof', 'to' {
			// Expression-level compile-time constructs: back up parser to before `$`
			// and parse as an ExprStmt wrapping a CompTimeExpr.
			p.index -= 2 // back to `$`
			expr := p.expr(.lowest)
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .expr_stmt
				pos:  start_pos
				data: ast.StmtData{
					es: ast.ExprStmtData{expr: expr}
				}
			})
		}
		'for' {
			// the host's counter contract: the parser counts, the CAT pass that expands the
			// statement decrements (`cat/comptime.w comptime_walk_stmt`)
			p.facts.stats.comptime.for_stmt++
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .comptime_stmt
				pos:  start_pos
				data: ast.StmtData{
					ct: ast.ComptimeStmtData{
						ct_ident:  .for
						stmt_body: p.comptime_for_stmt(start_pos)
						scope_id:  p.facts.cur_scope_id()
					}
				}
			})
		}
		'println', 'print', 'eprintln', 'eprint', 'error' {
			ct_ident := match ident {
				'println' { ast.CompileTimeIdent.println }
				'print' { ast.CompileTimeIdent.print }
				'eprintln' { ast.CompileTimeIdent.eprintln }
				'eprint' { ast.CompileTimeIdent.eprint }
				else { ast.CompileTimeIdent.error }
			}

			// the host's counter contract: the parser counts, the CAT pass that executes the
			// statement decrements (`cat/comptime.w comptime_stmt_print` / `comptime_stmt_error`)
			if ct_ident == .error {
				p.facts.stats.comptime.error_stmt++
			} else {
				p.facts.stats.comptime.println_stmt++
			}
			expr_id := p.expr(.lowest)
			inner := p.code_ast.make_stmt(ast.Stmt{
				kind: .expr_stmt
				pos:  start_pos
				data: ast.StmtData{
					es: ast.ExprStmtData{expr: expr_id}
				}
			})
			return p.code_ast.make_stmt(ast.Stmt{
				kind: .comptime_stmt
				pos:  start_pos
				data: ast.StmtData{
					ct: ast.ComptimeStmtData{
						ct_ident:  ct_ident
						stmt_body: inner
						scope_id:  p.facts.cur_scope_id()
					}
				}
			})
		}
		else {
			return p.error_stmt('(${@code.file}:${@code.line}) unsupported compile time statement \$${ident}'@error,
				pos: start_pos
			)
		}
	}
}

// comptime_for_stmt parses `$for <ident> in <iterable> { ... }` (NOTE: no `$for` part).
fn (p &Parser) comptime_for_stmt(start_pos w.Pos) ast.StmtId {
	ident_tok := p.cur()
	p.expect(.ident) or {
		return p.error_stmt('(${@code.file}:${@code.line}) `\$for` expects `\$for <ident> in <iterable> { ... }`: ${err.msg()}'@error,
			pos: start_pos
		)
	}
	p.expect(.key_in) or {
		return p.error_stmt('(${@code.file}:${@code.line}) expected `in` in `\$for`: ${err.msg()}'@error,
			pos: p.cur().pos
		)
	}
	p.state.anonymous++
	p.facts.scope_enter(p.facts.intern('#${p.state.anonymous}'@(p.facts.allocator)))
	defer {
		p.facts.scope_leave()
	}
	iterable := p.expr(.lowest)
	body_stmt := p.block_stmt(is_scoped: false)
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .for_stmt
		pos:  start_pos
		data: ast.StmtData{
			for: ast.ForData{
				cond:      iterable
				stmt_body: body_stmt
				style:     .for_in_array
				ident:     ident_tok.lexeme
			}
		}
	})
}

// c_block_stmt parses a `$c <lib> { ... }` block.
// TODO: a bit messy since it is not real W syntax ...
fn (p &Parser) c_block_stmt(start_pos w.Pos) ast.StmtId {
	lib_tok := p.cur()
	p.expect(.ident) or {
		return p.error_stmt('(${@code.file}:${@code.line}) `\$c` expects `\$c <lib> { ... }`'@error, pos: start_pos)
	}
	lib := lib_tok.lexeme
	p.expect(.lcbr) or {
		return p.error_stmt('(${@code.file}:${@code.line}) `\$c ${lib}` expects a `{ ... }` block'@error, pos: start_pos)
	}
	body_tok := p.cur()
	p.expect(.string) or {
		return p.error_stmt('(${@code.file}:${@code.line}) `\$c ${lib}` block is missing its closing `}`'@error,
			pos: start_pos
		)
	}

	// the lexer ate the closing `}` into the raw body string, so re-balance the depth
	p.state.depth--
	if p.mode == .fmt {
		lines := []string{@allocator: p.code_ast.allocator}
		for _, raw in body_tok.lexeme.split('\n', p.code_ast.allocator) {
			line := raw.trim_space(p.code_ast.allocator)
			if line != '' {
				lines << line
			}
		}
		return p.code_ast.make_stmt(ast.Stmt{
			kind: .c_block
			pos:  start_pos
			data: ast.StmtData{
				cblock: ast.CBlockData{
					lib:   lib
					lines: lines
				}
			}
		})
	}
	p.c_block(lib, body_tok.lexeme, start_pos)
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .semicolon
		pos:  start_pos
	})
}

// c_block "parse" each line of a `$c <lib> { ... }` body as a `facts.CFlag`.
// NOTE: the lexer already trimmed each line and dropped the empty ones.
fn (p &Parser) c_block(lib string, body string, pos w.Pos) {
	body_len := int(body.len)
	start := 0
	for start <= body_len {
		end := start
		for end < body_len && body.at(end) != `\n` {
			end++
		}
		if end == start {
			start = end + 1
			continue
		}
		// handed to facts (facts should also free it) so we use the facts allocator
		line := body.substr(start, end, p.facts.allocator)
		start = end + 1
		if line.starts_with('//') {
			p.facts.allocator.free(line.str)
			continue
		}
		if line.starts_with('\$flag') {
			// `$flag .c <text>` / `$flag .ld <text>`
			i := 5
			for i < int(line.len) && line.at(i) == ` ` {
				i++
			}
			sp := -1
			for j := i; j < int(line.len); j++ {
				if line.at(j) == ` ` {
					sp = j
					break
				}
			}
			if sp < 0 || i >= int(line.len) || line.at(i) != `.` {
				p.record_error('(${@code.file}:${@code.line}) `\$flag` in `\$c ${lib}` expects `.c` or `.ld` followed by text'@error,
					pos: pos
				)
				continue
			}
			tag := line.substr(i + 1, sp, p.allocator)
			text := line.substr(sp + 1, int(line.len), p.facts.allocator)
			// `record_c_flag` copies nothing. facts own `text` (freed in `Facts.free`)
			if tag == w.c_cflag_tag {
				p.facts.record_c_flag(.cflag, lib, text, pos)
			} else if tag == w.c_ldflag_tag {
				p.facts.record_c_flag(.ldflag, lib, text, pos)
			} else {
				p.record_error('(${@code.file}:${@code.line}) `\$flag` in `\$c ${lib}` must be `.c` or `.ld`, got `.${tag}`'@error,
					pos: pos
				)
				p.facts.allocator.free(text.str)
			}
			p.allocator.free(tag.str)
			p.facts.allocator.free(line.str)
			continue
		}
		if line.starts_with('#') {
			p.facts.record_c_flag(.line, lib, line, pos)
			continue
		}
		p.record_error('(${@code.file}:${@code.line}) unexpected entry in `\$c ${lib}` block: `${line}`'@error,
			pos:     pos
			details: w.Details{
				text: 'a `\$c` block accepts only `#include`/`#define`/... lines and `\$flag .c`/`\$flag .ld`'
			}
		)
		p.facts.allocator.free(line.str)
	}
}

// import_stmt parses the `<module path> [as <alias>]` part of `$import`.
fn (p &Parser) import_stmt(start_pos w.Pos) ast.StmtId {
	source_tok := p.cur()
	path := ''
	is_file_path := false
	alias_name := ''
	if source_tok.kind == .string {
		p.next()
		path = parse_string_expr_value(source_tok.lexeme, p.code_ast.allocator)
		is_file_path = true
	} else {
		path = p.module_path() or { return p.error_stmt(err.msg(), pos: source_tok.pos) }
		// the last path segment (`path.all_after_last('.')`), a view into the tree owned source
		alias_name = p.prev().lexeme
	}
	if p.match(.key_as) {
		alias_tok := p.cur()
		p.expect(.ident) or {
			return p.error_stmt('expected alias identifier after `as`', pos: alias_tok.pos)
		}
		alias_name = alias_tok.lexeme
	}
	if alias_name == '' {
		return p.error_stmt('`\$import` with a string path requires `as <alias>`', pos: source_tok.pos)
	}
	if !p.is_import(alias_name) {
		p.imports << alias_name
	}
	import_id := p.code_ast.make_stmt(ast.Stmt{
		kind: .import_stmt
		pos:  start_pos
		data: ast.StmtData{
			import: ast.ImportData{
				path:         path
				is_file_path: is_file_path
				alias_name:   alias_name
			}
		}
	})
	p.import_stmt_ids << import_id
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .comptime_stmt
		pos:  start_pos
		data: ast.StmtData{
			ct: ast.ComptimeStmtData{
				ct_ident:  .import
				stmt_body: import_id
				scope_id:  p.facts.cur_scope_id()
			}
		}
	})
}

// module_path parses a `.` separated module path (`w.cgen`).
fn (p &Parser) module_path() !string {
	ident_tok := p.cur()
	p.expect(.ident) or { return error('expected module identifier: ${err.msg()}'@error) }
	path := ident_tok.lexeme
	for p.match(.dot) {
		segment_tok := p.cur()
		p.expect(.ident) or {
			return error('`\$import x.y` supports only `.` separated identifiers'@error)
		}
		path = '${path}.${segment_tok.lexeme}'@(p.code_ast.allocator) // TODO: this is inefficient string concat?
	}
	return path
}
