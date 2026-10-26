// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
import w.token
import w.types

pub fn (mut p Parser) stmt() ast.StmtId {
	start_pos := p.cur().pos()
	keep := p.state.keep_prelude
	p.state.keep_prelude = false
	mark := p.state.prelude.len
	stmt_id := p.stmt_no_prelude()
	if p.mode == .fmt {
		p.ast.stmt_end_lines[stmt_id] = p.prev_token_skip_comments().pos().line
	}
	if keep || p.state.prelude.len == mark {
		return stmt_id
	}
	mut body := p.state.prelude[mark..].clone()
	p.state.prelude.trim(mark)
	stmt := p.ast.stmt(stmt_id)
	// `select` statement need no value
	if !(stmt is ast.ExprStmt && p.state.select_values[stmt.expr]) {
		body << stmt_id
	}
	return p.ast.make_stmt(ast.BlockStmt{
		pos:       start_pos
		body:      body
		is_scoped: false
		scope_id:  p.facts.cur_scope_id()
	})
}

fn (mut p Parser) stmt_no_prelude() ast.StmtId {
	mut tok := p.cur()

	// Attribute `@[<ident>(: <expr>;)]` checks
	if tok.kind == .at && p.peek(1).kind == .lsbr {
		attr_start_pos := tok.pos()
		for tok.kind == .at && p.peek(1).kind == .lsbr {
			p.attributes() or {
				return p.error_stmt('(${@FILE_LINE}) ${err.msg()}', pos: attr_start_pos)
			}
			tok = p.cur()
		}
		// `pub` can be between attributes and declaration (`@[params] pub struct`)
		decl_kind := if tok.kind == .key_pub { p.peek(1).kind } else { tok.kind }
		if decl_kind !in [.key_struct, .key_union, .key_enum, .key_fn]! {
			idents := p.state.attributes.collect_idents().join(', ')
			p.state.attributes.clear()
			return p.error_stmt('(${@FILE_LINE}) attribute(s) "${idents}" can currently only precede `struct`, `union`, `enum` or `fn` declarations, got `.${tok.kind}`',
				pos: attr_start_pos
			)
		}
		if decl_kind == .key_union && p.state.attributes.has(w.c_attr_params) {
			p.state.attributes.clear()
			return p.error_stmt('(${@FILE_LINE}) `@[params]` is only valid on `struct` declarations, not `union`',
				pos: attr_start_pos
			)
		}
	}

	// `pub` access marker "used" via `take_is_pub()`
	if tok.kind == .key_pub {
		if p.state.decl_stack.len != 0 {
			return p.error_stmt('(${@FILE_LINE}) `pub` is only allowed on top-level (module scope) declarations',
				pos: tok.pos()
			)
		}
		p.next() // consume `pub`
		tok = p.cur()
		valid_after_pub := tok.kind in [.key_fn, .key_struct, .key_union, .key_enum, .key_alias]!
			|| (tok.kind == .ident && p.peek(1).kind in [.decl_assign, .colon_colon, .colon]!)
		if !valid_after_pub {
			return p.error_stmt('(${@FILE_LINE}) `pub` must precede a `fn`, `struct`, `union`, `enum`, `alias` or `::`/`:=` declaration, got `.${tok.kind}`',
				pos: tok.pos()
			)
		}
		p.state.is_pub = true
	}

	return match tok.kind {
		.key_assert {
			p.assert_stmt()
		}
		.ident {
			peek_kind := p.peek(1).kind

			// `<label>: for ...`
			if peek_kind == .colon && p.peek(2).kind == .key_for {
				p.labeled_for_stmt()
			} else if peek_kind in [.decl_assign, .colon_colon, .colon]! {
				// ident := / :: / :<type>= / :<type>:
				p.decl_stmt()
			} else {
				p.ast.make_stmt(ast.ExprStmt{
					pos:  tok.pos()
					expr: p.expr(.lowest)
				})
			}
		}
		.lcbr {
			p.block_stmt()
		}
		.semicolon {
			p.semicolon_stmt()
		}
		.key_if {
			p.ast.make_stmt(ast.ExprStmt{
				pos:  tok.pos()
				expr: p.if_expr(false)
			})
		}
		.key_fn {
			p.fn_decl()
		}
		.key_struct {
			p.struct_decl_stmt()
		}
		.key_union {
			p.union_decl_stmt()
		}
		.key_enum {
			p.enum_decl_stmt()
		}
		.key_alias {
			p.alias_decl_stmt()
		}
		.key_for {
			p.for_stmt()
		}
		.key_break {
			p.break_stmt()
		}
		.key_continue {
			p.continue_stmt()
		}
		.key_return {
			p.return_stmt()
		}
		.key_match {
			p.ast.make_stmt(ast.ExprStmt{
				pos:  tok.pos()
				expr: p.match_expr(false)
			})
		}
		.key_push_context {
			p.context_push_stmt()
		}
		.key_defer {
			p.defer_stmt()
		}
		.key_context {
			// `context` in statement position is an expression (e.g. `context.field = value`)
			p.ast.make_stmt(ast.ExprStmt{
				pos:  tok.pos()
				expr: p.expr(.lowest)
			})
		}
		.dollar {
			p.comp_time_stmt()
		}
		// p.import_stmt(token.IMPORT)
		else {
			// If nothing found above assume an expression statement
			p.ast.make_stmt(ast.ExprStmt{
				pos:  tok.pos()
				expr: p.expr(.lowest)
			})
		}
	}
}

// attributes parses trailing struct params ("named arguments") like: `@[<ident>(: <expr>)(; <ident>(: <expr>))*]`.
fn (mut p Parser) attributes() ! {
	p.expect(.at)!
	p.expect(.lsbr)!
	for !p.done() {
		ident_tok := p.cur()
		p.expect(.ident) or { return error('expected attribute identifier: ${err.msg()}') }
		mut value_expr := ast.ExprId(ast.c_nothing)
		if p.match(.colon) {
			value_expr = p.expr(.lowest)
		}
		mut slot := -1
		for i, a in p.state.attributes {
			if a.ident == '' {
				slot = i
				break
			}
		}
		if slot == -1 {
			return error('too many attributes. Use max ${p.state.attributes.len} per declaration')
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
	p.expect(.rsbr) or { return error('expected "]" at end of attribute block: ${err.msg()}') }
}

// take_attributes returns and clears `p.state.attributes`.
fn (mut p Parser) take_attributes() [4]ast.Attribute {
	out := p.state.attributes
	p.state.attributes.clear()
	return out
}

fn (mut p Parser) take_is_pub() bool {
	out := p.state.is_pub
	p.state.is_pub = false
	return out
}

// register_foreign_type registers a type `ident` for `@[foreign: <lib>]`, `@[typedef]`, used for C interop.
fn (mut p Parser) register_foreign_type(ident string) {
	if !p.state.attributes.has(w.c_attr_foreign) && !p.state.attributes.has(w.c_attr_typedef) {
		return
	}
	mut lib := ''
	for a in p.state.attributes {
		if a.ident == w.c_attr_foreign && a.value != ast.c_nothing {
			v := p.ast.expr(a.value)
			if v is ast.IdentExpr {
				lib = v.value
			}
			break
		}
	}
	p.foreign_type_idents['${p.declaring_scope_id()}.${ident}'] = lib
	p.foreign_type_names[ident] = true
}

// TODO: should maybe be done as config via cur_scope_id?
// declaring_scope_id returns the current scope with anonymous block segments (`#1`, `for#1`) trimmed.
fn (mut p Parser) declaring_scope_id() string {
	mut id := p.facts.cur_scope_id()
	for id.contains('.') && id.all_after_last('.').contains('#') {
		id = id.all_before_last('.')
	}
	return id
}

fn (p &Parser) foreign_type_lib(scope_id string, ident string) ?string {
	if !p.foreign_type_names[ident] {
		return none
	}
	mut s := scope_id
	for {
		if lib := p.foreign_type_idents['${s}.${ident}'] {
			return lib
		}
		if !s.contains('.') {
			break
		}
		s = s.all_before_last('.')
	}
	return none
}

fn (mut p Parser) is_type_ident(ident string) bool {
	return w.is_type_ident(ident) || p.declared_type_idents[ident]
		|| p.foreign_type_lib(p.facts.cur_scope_id(), ident) != none
}

fn (mut p Parser) register_declared_type(ident string) {
	p.declared_type_idents[ident] = true
}

@[params]
pub struct BlockStmtConfig {
	is_scoped bool = true // == false; will act as a collection of statements, useful for reuse
}

// block_stmt parses code like `{ ... }`.
pub fn (mut p Parser) block_stmt(config BlockStmtConfig) ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	start_pos := p.cur().pos()
	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of block statement ${err.msg()}',
			pos: start_pos
		)
	}
	p.facts.scope_enter(ast.Stmt(ast.BlockStmt{
		pos:       start_pos
		is_scoped: config.is_scoped
		scope_id:  '${w.c_unused_scope_id} (parser block_stmt)'
	}))
	defer {
		p.facts.scope_leave(p.ast.stmt($res()))
	}
	scope_id := p.facts.cur_scope_id()

	// return early on empty body
	rcbr_pos := p.cur().pos()
	if p.match(.rcbr) {
		return p.ast.make_stmt(ast.BlockStmt{
			pos:       start_pos.extend(rcbr_pos)
			is_scoped: config.is_scoped
			scope_id:  scope_id
		})
	}
	mut body := []ast.StmtId{}
	mut has_return := false
	mut is_unreachable_reported := false
	for !p.done() {
		body << p.stmt()
		// `return 1; x :: 2`
		stmt := p.ast.stmt(body.last())
		if has_return && !is_unreachable_reported && stmt !is ast.SemicolonStmt {
			p.errors << p.make_w_error('unreachable code',
				pos:     stmt.pos
				details: w.Details{
					text: 'a `return` before it in the same block always returns first'
				}
			)
			is_unreachable_reported = true
		}
		if stmt is ast.ReturnStmt {
			has_return = true
		}
		end_pos := p.cur().pos()
		if p.match(.rcbr) {
			if body.len > 0 {
				last_stmt := p.ast.stmt(body.last())
				if last_stmt is ast.SemicolonStmt {
					body.delete_last()
				}
			}
			return p.ast.make_stmt(ast.BlockStmt{
				pos:       start_pos.extend(end_pos)
				body:      body
				is_scoped: config.is_scoped
				scope_id:  scope_id
			})
		}
	}
	return p.error_stmt('(${@FILE_LINE}) could not find end of block statement', pos: start_pos)
}

// decl_stmt parses `x :: <expr>`, `x := <expr>`, `x :<type>: <expr>` or `x :<type>= <expr>`
pub fn (mut p Parser) decl_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	is_pub := p.take_is_pub()
	ident := p.cur()
	p.expect(.ident) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse declaration statement ${err.msg()}',
			pos: ident.pos()
		)
	}
	// Disallow shadowing of primitive/builtin type names early.
	if w.is_builtin_type_ident(ident.lexeme) {
		return p.error_stmt('(${@FILE_LINE}) shadowing of built-in types like `${ident.lexeme}` is not allowed',
			pos: ident.pos()
		)
	}
	tok := p.cur()
	p.expect_any(.decl_assign, .colon_colon, .colon) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse declaration statement ${err.msg()}',
			pos: tok.pos()
		)
	}

	mut is_const := tok.kind == .colon_colon

	mut type_hint := types.c_type_unknown
	if tok.kind == .colon {
		type_hint = p.type()
		tok_end := p.cur()
		p.expect_any(.colon, .assign) or {
			return p.error_stmt('(${@FILE_LINE}) expected ":" or "=" after type hint in declaration statement',
				pos: tok.pos().extend(tok_end.pos())
			)
		}
		if tok_end.kind == .colon {
			is_const = true
		}
	}

	scope_id := p.facts.cur_scope_id()

	mut hints := w.Hints.zero()
	if is_const {
		hints.set(.const)
	}
	hints.set(.compile_time_const)
	mut decl_data := DeclData{
		ident: ident.lexeme
		hints: hints
	}
	p.state.decl_stack << decl_data

	// `... $foreign <lib> '<sym>'` parses an, external, FFI symbol (function or constant).
	mut foreign := ?ast.Foreign(none)
	if p.at_combined_ident(.dollar, w.c_comptime_foreign_ident) {
		if type_hint.is_unknown() {
			return p.error_stmt('(${@FILE_LINE}) `\$foreign` binding requires a type hint',
				pos: p.cur().pos()
			)
		}
		if !is_const {
			return p.error_stmt('(${@FILE_LINE}) `\$foreign` binding must use `::` (const), not `:=`',
				pos: p.cur().pos()
			)
		}
		p.next() // $
		p.next() // foreign
		lib_tok := p.cur()
		p.expect(.ident) or {
			return p.error_stmt('(${@FILE_LINE}) expected library identifier after `\$foreign`: ${err.msg()}',
				pos: lib_tok.pos()
			)
		}
		// The `fn`` in `$foreign <lib> fn '<getter>'`
		mut is_getter := false
		if p.cur().kind == .key_fn && p.cur().pos().line == lib_tok.pos().line {
			is_getter = true
			p.next() // fn
		}
		// `'<sym>'` is optional, defaults to the W ident.
		mut symbol := ident.lexeme
		if p.cur().kind == .string {
			sym_tok := p.cur()
			p.expect(.string) or {
				return p.error_stmt('(${@FILE_LINE}) error parsing `\$foreign ${lib_tok.lexeme}` symbol literal: ${err.msg()}',
					pos: sym_tok.pos()
				)
			}
			symbol = parse_string_expr_value(sym_tok.lexeme)
			if symbol == '' {
				return p.error_stmt('(${@FILE_LINE}) `\$foreign` symbol must not be empty',
					pos: sym_tok.pos()
				)
			}
			if !is_getter && symbol == ident.lexeme {
				return p.error_stmt('(${@FILE_LINE}) `\$foreign` symbol "${symbol}" matches the W identifier name. No need for the symbol (function or constant) name after the library name',
					pos: sym_tok.pos()
				)
			}
		} else if is_getter {
			return p.error_stmt('(${@FILE_LINE}) `\$foreign ${lib_tok.lexeme} fn` requires an explicit symbol naming the accessor function',
				pos: p.cur().pos()
			)
		}
		foreign = ast.Foreign{
			lib:       lib_tok.lexeme
			symbol:    symbol
			is_getter: is_getter
		}
	}

	p.state.decl_stack[p.state.decl_stack.len - 1].value_token_index = p.index
	value := if foreign != none { ast.ExprId(ast.c_nothing) } else { p.expr(.lowest) }

	// TODO: move to a CAT check step or via the top level graph solver... ?
	value_expr := p.ast.expr(value)
	if e := value_expr.lookup_ident(&p.ast, ident.lexeme) {
		// a := a
		if e is ast.IdentExpr {
			return p.error_stmt('(${@FILE_LINE}) can not declare "${ident.lexeme}" since it contains itself as a value',
				pos: ident.pos().extend(e.pos)
			)
		}
	}
	// `no_arg :: fn a() {}`
	if value_expr is ast.FnExpr && !value_expr.is_anonymous && value_expr.ident != ident.lexeme {
		p.errors << p.make_w_error('fn literal named `${value_expr.ident}` is declared as `${ident.lexeme}`',
			pos:     value_expr.pos
			details: w.Details{
				text: 'either remove the name or use `${ident.lexeme}` for both idents: `${ident.lexeme} :: fn ${ident.lexeme}() { ... }`'
			}
		)
	}

	decl_data = p.state.decl_stack.pop()
	if p.mode != .fmt && foreign == none {
		if !p.ast.can_be_used_at_compile_time(value_expr) {
			decl_data.hints.clear(.compile_time_const)
		}
	}

	if is_pub && foreign != none {
		return p.error_stmt('(${@FILE_LINE}) `\$foreign` declarations can not be `pub`. Wrap them in a W function',
			pos: ident.pos()
		)
	}

	decl_stmt := ast.DeclStmt{
		pos:       ident.pos()
		ident:     ident.lexeme
		scope_id:  scope_id
		value:     value
		hints:     decl_data.hints
		foreign:   ast.opt_foreign(foreign)
		type_hint: type_hint
		is_pub:    is_pub
	}

	return p.ast.make_stmt(decl_stmt)
}

// assert_stmt parses `assert <expr>, <expr>`
pub fn (mut p Parser) assert_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	p.expect(.key_assert) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse assert statement ${err.msg()}',
			pos: start_pos
		)
	}
	expr_start := p.index
	expr := p.expr(.lowest)
	expr_end := p.index
	mut message := ast.c_nothing
	if p.cur().kind == .comma {
		p.next()
		message = p.expr(.lowest)
	}
	return p.ast.make_stmt(p.assert_info(ast.AssertStmt{
		pos:     start_pos
		expr:    expr
		message: message
	}, p.assert_source(expr_start, expr_end)))
}

// print_stmt parses `(e)print(ln)(<expr>)`
pub fn (mut p Parser) print_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	start_pos := tok.pos()
	if tok.lexeme !in w.print_identifiers {
		return p.error_stmt('(${@FILE_LINE}) encountered unsupported print statement',
			pos: start_pos
		)
	}
	kind := match tok.lexeme {
		'println' { ast.PrintKind.println }
		'print' { ast.PrintKind.print }
		'eprintln' { ast.PrintKind.eprintln }
		else { ast.PrintKind.eprint }
	}
	p.expect(.ident) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse print statement ${err.msg()}',
			pos: start_pos
		)
	}
	p.expect(.lpar) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse print statement ${err.msg()}',
			pos: start_pos
		)
	}
	expr_id := p.expr(.lowest)
	expr_resolved := p.ast.expr(expr_id)
	if expr_resolved is ast.ErrorExpr {
		return p.ast.make_stmt(expr_resolved.to_stmt())
	}
	p.expect(.rpar) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse print statement ${err.msg()}',
			pos: start_pos
		)
	}
	return p.ast.make_stmt(ast.PrintStmt{
		pos:  start_pos
		kind: kind
		expr: expr_id
	})
}

// if_expr parses `if <expr> <{block stmt}> [else if <expr> <{block stmt}>]* [else <{block stmt}>]`
pub fn (mut p Parser) if_expr(is_expr bool) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	p.expect(.key_if) or {
		return p.error_expr('(${@FILE_LINE}) could not parse if expression ${err.msg()}',
			pos: start_pos
		)
	}
	// Option/result unwrap: `if x := f() { /* x is the unwrapped value */ }`
	mut unwrap_ident := ''
	if p.cur().kind == .ident && p.peek(1).kind == .decl_assign {
		unwrap_ident = p.cur().lexeme
		p.next() // consume the unwrap identifier
		p.next() // consume `:=`
	}
	condition := p.expr(.lowest)
	if unwrap_ident != '' {
		p.chan_guard_pop(condition)
	}

	body_stmt := p.block_stmt()

	mut elseif := []ast.ElseIf{}
	for !p.done() && p.cur().kind == .key_else && p.peek(1).kind == .key_if {
		elseif_pos := p.cur().pos()
		p.expect(.key_else) or {
			return p.error_expr('(${@FILE_LINE}) could not parse else in else if expression ${err.msg()}',
				pos: elseif_pos
			)
		}
		p.expect(.key_if) or {
			return p.error_expr('(${@FILE_LINE}) could not parse if in else if expression ${err.msg()}',
				pos: p.cur().pos()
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

	mut else_stmt := ast.StmtId(ast.c_nothing)
	if p.match(.key_else) {
		else_stmt = p.block_stmt()
	}

	return p.ast.make_expr(ast.IfExpr{
		pos:          start_pos
		is_expr:      is_expr
		cond:         condition
		body:         body_stmt
		elseif:       elseif
		else:         else_stmt
		unwrap_ident: unwrap_ident
	})
}

// match_expr parses `match <expr> { <case_expr> { <body> } ... [else { <body> }] }`
// and desugars to `IfExpr` with match_expr set.
pub fn (mut p Parser) match_expr(is_expr bool) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	p.expect(.key_match) or {
		return p.error_expr('(${@FILE_LINE}) could not parse match expression ${err.msg()}',
			pos: start_pos
		)
	}

	match_expr := p.expr(.lowest)

	p.expect(.lcbr) or {
		return p.error_expr('(${@FILE_LINE}) expected "{" after match expression ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	// Parse first case
	if p.cur().kind == .rcbr || p.cur().kind == .key_else {
		return p.error_expr('(${@FILE_LINE}) match expression must have at least one case',
			pos: p.cur().pos()
		)
	}

	first_cond := p.match_case_cond(match_expr)
	case_expr_body := p.block_stmt()

	// Parse remaining cases as else-if branches
	mut elseif := []ast.ElseIf{}
	for !p.done() && p.cur().kind != .rcbr && p.cur().kind != .key_else {
		elseif_pos := p.cur().pos()
		elseif_cond := p.match_case_cond(match_expr)
		elseif_body := p.block_stmt()

		elseif << ast.ElseIf{
			pos:  elseif_pos
			cond: elseif_cond
			body: elseif_body
		}
	}

	// Parse optional else branch
	mut else_stmt := ast.StmtId(ast.c_nothing)
	if p.match(.key_else) {
		else_stmt = p.block_stmt()
	}

	p.expect(.rcbr) or {
		return p.error_expr('(${@FILE_LINE}) expected "}" to close match expression ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	return p.ast.make_expr(ast.IfExpr{
		pos:        start_pos
		is_expr:    is_expr
		match_expr: match_expr
		cond:       first_cond
		body:       case_expr_body
		elseif:     elseif
		else:       else_stmt
	})
}

fn (mut p Parser) match_case_cond(match_expr ast.ExprId) ast.ExprId {
	mut cond := ast.ExprId(ast.c_nothing)
	for !p.done() {
		val_pos := p.cur().pos()
		val := p.expr(.lowest)
		cmp := p.ast.make_expr(ast.InfixExpr{
			pos:      val_pos
			left:     match_expr
			operator: token.make(.eq, '==', val_pos)
			right:    val
		})
		cond = if cond == ast.c_nothing {
			cmp
		} else {
			p.ast.make_expr(ast.InfixExpr{
				pos:      val_pos
				left:     cond
				operator: token.make(.or, '||', val_pos)
				right:    cmp
			})
		}
		if !p.match(.comma) {
			break
		}
	}
	return cond
}

// comptime_if_expr parses `<cond> { ... } $else { ... }` after `$if` has been consumed.
pub fn (mut p Parser) comptime_if_expr(is_expr bool) ast.ExprId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()

	condition := p.expr(.lowest)
	body_stmt := p.block_stmt()

	mut elseif := []ast.ElseIf{}
	mut else_stmt := ast.StmtId(ast.c_nothing)
	for !p.done() && p.at_combined_ident(.dollar, w.c_keyword_else_ident) {
		elseif_pos := p.cur().pos()
		p.expect(.dollar) or {
			return p.error_expr('(${@FILE_LINE}) could not parse \$ in `\$else`: ${err.msg()}',
				pos: elseif_pos
			)
		}
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) could not parse else in `\$else`: ${err.msg()}',
				pos: elseif_pos
			)
		}

		if p.at_combined_ident(.dollar, w.c_keyword_if_ident) {
			p.expect(.dollar) or {
				return p.error_expr('(${@FILE_LINE}) could not parse \$ in `\$else \$if`: ${err.msg()}',
					pos: p.cur().pos()
				)
			}
			p.expect(.ident) or {
				return p.error_expr('(${@FILE_LINE}) could not parse if in `\$else \$if`: ${err.msg()}',
					pos: p.cur().pos()
				)
			}
			elseif << ast.ElseIf{
				pos:  elseif_pos
				cond: p.expr(.lowest)
				body: p.block_stmt()
			}
		} else if p.cur().kind == .key_if {
			return p.error_expr('unexpected `if` after `\$else`, did you mean `\$else \$if`?',
				pos: p.cur().pos()
			)
		} else {
			else_stmt = p.block_stmt()
			break
		}
	}

	if p.cur().kind == .key_else {
		return p.error_expr('unexpected `else` after `\$if` body, did you mean `\$else`?',
			pos: p.cur().pos()
		)
	}

	return p.ast.make_expr(ast.IfExpr{
		pos:     start_pos
		is_expr: is_expr
		cond:    condition
		body:    body_stmt
		elseif:  elseif
		else:    else_stmt
	})
}

// comptime_if_stmt wraps comptime_if_expr as a statement.
pub fn (mut p Parser) comptime_if_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	return p.ast.make_stmt(ast.ExprStmt{
		pos:  start_pos
		expr: p.comptime_if_expr(false)
	})
}

// for_stmt parses `for (<expr>); (<expr>); (<expr>) <{block stmt}>`
pub fn (mut p Parser) for_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	mut pos := p.cur().pos()
	start_pos := pos
	p.expect(.key_for) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse for statement ${err.msg()}', pos: pos)
	}

	p.facts.scope_enter(ast.Stmt(ast.ForStmt{
		pos: start_pos
	}))
	defer {
		p.facts.scope_leave(p.ast.stmt($res()))
	}

	// `for <ident> in <start>..<end> { <body> }`  (range)
	// `for <ident> in <iterable> { <body> }`  (array)
	// `for <ident>, <ident> in <iterable> { <body> }`  (array with index)
	is_for_in := p.cur().kind == .ident && p.peek(1).kind in [.key_in, .comma]!
	if is_for_in {
		first_tok := p.cur()
		p.expect(.ident) or {
			return p.error_stmt('(${@FILE_LINE}) could not parse for-in ident: ${err.msg()}',
				pos: first_tok.pos()
			)
		}
		mut key_ident := ''
		mut val_ident := first_tok.lexeme
		if p.cur().kind == .comma {
			p.expect(.comma) or {
				return p.error_stmt('(${@FILE_LINE}) expected `,` in for-in idents: ${err.msg()}',
					pos: p.cur().pos()
				)
			}
			second_tok := p.cur()
			p.expect(.ident) or {
				return p.error_stmt('(${@FILE_LINE}) expected value ident after `,` in for-in: ${err.msg()}',
					pos: second_tok.pos()
				)
			}
			key_ident = first_tok.lexeme
			val_ident = second_tok.lexeme
		}
		p.expect(.key_in) or {
			return p.error_stmt('(${@FILE_LINE}) expected `in` in for-in: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		start_expr := p.expr(.lowest)
		if p.cur().kind == .dot_dot {
			if key_ident != '' {
				return p.error_stmt('index variable is not allowed with range `for`',
					pos: first_tok.pos()
				)
			}
			p.expect(.dot_dot) or {
				return p.error_stmt('(${@FILE_LINE}) expected `..` in for-in range: ${err.msg()}',
					pos: p.cur().pos()
				)
			}
			end_expr := p.expr(.lowest)
			body_stmt := p.block_stmt(is_scoped: false)
			return p.ast.make_stmt(ast.ForStmt{
				pos:   start_pos
				cond:  start_expr
				incr:  end_expr
				body:  body_stmt
				style: .for_in_range
				ident: val_ident
			})
		}
		body_stmt := p.block_stmt(is_scoped: false)
		return p.ast.make_stmt(ast.ForStmt{
			pos:       start_pos
			cond:      start_expr
			body:      body_stmt
			style:     .for_in_array
			ident:     val_ident
			key_ident: key_ident
		})
	}

	// infinite loop
	// `for <{block stmt}>`
	if p.cur().kind == .lcbr {
		body_stmt := p.block_stmt(is_scoped: false)
		cond_expr := p.ast.make_expr(ast.BasicLitExpr{
			pos:   start_pos
			kind:  .bool
			value: 'true'
		})
		return p.ast.make_stmt(ast.ForStmt{
			pos:   start_pos
			cond:  cond_expr
			body:  body_stmt
			style: .while
		})
	}

	mut ignored_semi := p.ignore.contains(.semicolon)
	if ignored_semi {
		p.ignore.delete(p.ignore.index(.semicolon))
	}
	defer {
		if ignored_semi {
			p.ignore << .semicolon
		}
	}
	prelude_mark := p.state.prelude.len
	p.state.keep_prelude = true
	init := p.stmt()
	// `for select { ... } { ... }`
	prelude := p.state.prelude[prelude_mark..].clone()
	p.state.prelude.trim(prelude_mark)
	pos = p.cur().pos()
	p.expect(.semicolon) or {
		init_stmt := p.ast.stmt(init)
		if init_stmt is ast.ExprStmt {
			// `for <expr> <{block stmt}>`
			if p.cur().kind == .lcbr {
				if ignored_semi {
					ignored_semi = false
					p.ignore << .semicolon
				}
				body_stmt := p.block_stmt(is_scoped: false)
				if prelude.len > 0 {
					return p.select_for_stmt(start_pos, prelude, init_stmt.expr, body_stmt)
				}
				cond := p.ast.expr(init_stmt.expr)
				if cond is ast.IfExpr {
					// `for if ... { } else { } { ... }`
					p.ast.set_expr(init_stmt.expr, ast.IfExpr{
						...cond
						is_expr: true
					})
				}
				return p.ast.make_stmt(ast.ForStmt{
					pos:   start_pos
					cond:  init_stmt.expr
					body:  body_stmt
					style: .while
				})
			}
		}
		return p.error_stmt('(${@FILE_LINE}) could not parse for statement *initializer* expression ${err.msg()}',
			pos: pos
		)
	}
	if prelude.len > 0 {
		return p.error_stmt('(${@FILE_LINE}) `select` is not supported in the initializer of a `for` loop',
			pos: start_pos
		)
	}
	cond := p.expr(.lowest)
	pos = p.cur().pos()
	p.expect(.semicolon) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse for statement *condition* expression ${err.msg()}',
			pos: pos
		)
	}
	if ignored_semi {
		ignored_semi = false
		p.ignore << .semicolon
	}

	incr := p.expr(.lowest)

	body_stmt := p.block_stmt(is_scoped: false)

	return p.ast.make_stmt(ast.ForStmt{
		pos:   start_pos
		init:  init
		cond:  cond
		incr:  incr
		body:  body_stmt
		style: .for
	})
}

pub fn (mut p Parser) break_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	mut pos := p.cur().pos()
	p.expect(.key_break) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse break statement ${err.msg()}', pos: pos)
	}
	return p.ast.make_stmt(ast.BreakStmt{
		pos:      pos
		scope_id: p.facts.cur_scope_id()
		label:    p.loop_label(pos)
	})
}

pub fn (mut p Parser) continue_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	mut pos := p.cur().pos()
	p.expect(.key_continue) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse continue statement ${err.msg()}',
			pos: pos
		)
	}
	return p.ast.make_stmt(ast.ContinueStmt{
		pos:      pos
		scope_id: p.facts.cur_scope_id()
		label:    p.loop_label(pos)
	})
}

// loop_label parses the optional `<label>` of `break <label>` / `continue <label>` (same line as `pos`).
fn (mut p Parser) loop_label(pos w.Pos) string {
	tok := p.cur()
	if tok.kind != .ident || tok.pos().line != pos.line {
		return ''
	}
	p.next()
	return tok.lexeme
}

// labeled_for_stmt parses `<label>: for ...`.
pub fn (mut p Parser) labeled_for_stmt() ast.StmtId {
	label_tok := p.cur()
	p.next() // consume `<label>`
	p.next() // consume `:`
	for_id := p.for_stmt()
	for_stmt := p.ast.stmt(for_id)
	if for_stmt is ast.ForStmt {
		mut labeled := for_stmt
		labeled.label = label_tok.lexeme
		p.ast.set_stmt(for_id, labeled)
	}
	return for_id
}

pub fn (mut p Parser) return_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	mut pos := p.cur().pos()
	p.expect(.key_return) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse continue statement ${err.msg()}',
			pos: pos
		)
	}
	mut expr := ast.ExprId(ast.c_nothing)
	if p.cur().kind != .rcbr {
		expr = p.expr(.lowest)
	}

	return p.ast.make_stmt(ast.ReturnStmt{
		pos:  pos
		expr: expr
	})
}

// context_push_stmt parses `push_context { <body> }`
pub fn (mut p Parser) context_push_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	pos := p.cur().pos()
	p.expect(.key_push_context) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse `push_context` statement: ${err.msg()}',
			pos: pos
		)
	}
	body := p.block_stmt()
	p.facts.code.has_context = true
	return p.ast.make_stmt(ast.ContextPushStmt{
		pos:  pos
		body: body
	})
}

// defer_stmt parses `defer { <body> }` and `defer(fn) { <body> }`.
pub fn (mut p Parser) defer_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	pos := p.cur().pos()
	p.expect(.key_defer) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse `defer` statement: ${err.msg()}',
			pos: pos
		)
	}
	mut mode := ast.DeferMode.scoped
	if p.match(.lpar) {
		mode_tok := p.cur()
		mode_lexeme := mode_tok.lexeme
		// Accept either `key_fn` keyword or a bare ident equal to "fn"
		if mode_tok.kind == .key_fn || (mode_tok.kind == .ident && mode_lexeme == 'fn') {
			p.next()
			mode = .function
		} else {
			return p.error_stmt('(${@FILE_LINE}) unknown `defer` mode: `${mode_lexeme}`, only `defer(fn)` is allowed',
				pos: mode_tok.pos()
			)
		}
		p.expect(.rpar) or {
			return p.error_stmt('(${@FILE_LINE}) expected ")" after `defer(fn`: ${err.msg()}',
				pos: p.cur().pos()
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
	return p.ast.make_stmt(ast.DeferStmt{
		pos:           pos
		mode:          mode
		body:          body
		uses_returned: uses_returned
	})
}

// struct_decl_stmt parses `struct Name <{fields}>`
pub fn (mut p Parser) struct_decl_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	is_pub := p.take_is_pub()
	start_pos := p.cur().pos()
	p.expect(.key_struct) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse struct declaration statement ${err.msg()}',
			pos: start_pos
		)
	}
	mut ident := '<anon struct>'
	cur_tok := p.cur()
	if p.match(.ident) {
		ident = p.peek(-1).lexeme
	} else if w.is_complex_type_ident(cur_tok.lexeme) && p.match(cur_tok.kind) {
		ident = p.peek(-1).lexeme
	} else {
		return p.error_stmt('(${@FILE_LINE}) anonymous structs are not supported',
			pos: p.cur().pos()
		)
	}
	p.register_foreign_type(ident) // `@[foreign: <lib>] struct <c_name>` for e.g. C lowercase names
	p.register_declared_type(ident)
	poly_params := p.parse_poly_param_decls() // optional `.<$N int, $T>` polymorphic parameters

	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of struct declaration statement body ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	struct_attrs := p.take_attributes()

	mut hints := w.Hints.zero()
	hints.set(.const | .compile_time_const)
	p.state.decl_stack << DeclData{
		ident: ident
		hints: hints
	}
	defer {
		p.state.decl_stack.pop()
	}

	// empty bodied struct
	empty_rcbr := p.cur().pos()
	if p.match(.rcbr) {
		return p.ast.make_stmt(ast.UnionOrStructDeclStmt{
			pos:         start_pos.extend(empty_rcbr)
			ident:       ident
			scope_id:    p.facts.cur_scope_id()
			is_pub:      is_pub
			hints:       hints
			poly_params: poly_params
			attributes:  struct_attrs
		})
	}

	mut fields := []ast.StructField{}
	for !p.done() {
		field := p.struct_field_decl() or {
			return p.error_stmt('(${@FILE_LINE}) could not parse struct field declaration ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		fields << field
		rcbr := p.cur().pos()
		if p.match(.rcbr) {
			decl_data := p.state.decl_stack.last()
			return p.ast.make_stmt(ast.UnionOrStructDeclStmt{
				pos:         start_pos.extend(rcbr)
				ident:       ident
				scope_id:    p.facts.cur_scope_id()
				is_pub:      is_pub
				fields:      fields
				poly_params: poly_params
				hints:       decl_data.hints
				attributes:  struct_attrs
			})
		}
	}
	return p.error_stmt('(${@FILE_LINE}) could not find end of struct declaration statement body',
		pos: start_pos
	)
}

// union_decl_stmt parses `union Name <{fields}>`
pub fn (mut p Parser) union_decl_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	is_pub := p.take_is_pub()
	start_pos := p.cur().pos()
	p.expect(.key_union) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse union declaration statement ${err.msg()}',
			pos: start_pos
		)
	}
	mut ident := '<anon union>'
	if p.match(.ident) {
		ident = p.peek(-1).lexeme
	} else {
		return p.error_stmt('(${@FILE_LINE}) anonymous unions are not supported',
			pos: p.cur().pos()
		)
	}
	p.register_declared_type(ident)
	poly_params := p.parse_poly_param_decls() // optional `.<$N int, $T>` polymorphic parameters

	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of union declaration statement body ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	union_attrs := p.take_attributes()

	mut hints := w.Hints.zero()
	hints.set(.const | .compile_time_const)
	p.state.decl_stack << DeclData{
		ident: ident
		hints: hints
	}
	defer {
		p.state.decl_stack.pop()
	}

	// empty bodied union
	empty_rcbr := p.cur().pos()
	if p.match(.rcbr) {
		return p.ast.make_stmt(ast.UnionOrStructDeclStmt{
			pos:         start_pos.extend(empty_rcbr)
			ident:       ident
			scope_id:    p.facts.cur_scope_id()
			is_union:    true
			is_pub:      is_pub
			hints:       hints
			poly_params: poly_params
			attributes:  union_attrs
		})
	}

	mut fields := []ast.StructField{}
	for !p.done() {
		field := p.struct_field_decl() or {
			return p.error_stmt('(${@FILE_LINE}) could not parse union field declaration ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		fields << field
		rcbr := p.cur().pos()
		if p.match(.rcbr) {
			decl_data := p.state.decl_stack.last()
			return p.ast.make_stmt(ast.UnionOrStructDeclStmt{
				pos:         start_pos.extend(rcbr)
				ident:       ident
				scope_id:    p.facts.cur_scope_id()
				is_union:    true
				is_pub:      is_pub
				fields:      fields
				poly_params: poly_params
				hints:       decl_data.hints
				attributes:  union_attrs
			})
		}
	}
	return p.error_stmt('(${@FILE_LINE}) could not find end of union declaration statement body',
		pos: start_pos
	)
}

pub fn (mut p Parser) fn_decl() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	mut cur := p.cur()
	start_pos := cur.pos()

	is_pub := p.take_is_pub()
	attributes := p.take_attributes()

	peek := p.peek(1)
	ident := if peek.kind == .ident {
		peek.lexeme
	} else {
		''
	}

	// NOTE: allow functions and methods to be named after built-in types? Should be fine...
	// if ident != '' && w.is_builtin_type_ident(ident) {
	// 	return p.error_stmt('(${@FILE_LINE}) shadowing of built-in types like `${ident}` is not allowed',
	// 		pos: peek.pos()
	// 	)
	// }

	mut hints := w.Hints.zero()
	hints.set(.const | .compile_time_const)

	mut decl_data := DeclData{
		ident: ident
		hints: hints
	}
	p.state.decl_stack << decl_data
	defer { p.state.decl_stack.pop() }

	fn_expr_id := p.fn_expr()

	decl_data = p.state.decl_stack.last()

	fn_expr_resolved := p.ast.expr(fn_expr_id)
	if fn_expr_resolved !is ast.FnExpr {
		if fn_expr_resolved is ast.ErrorExpr {
			return p.ast.make_stmt((fn_expr_resolved as ast.ErrorExpr).to_stmt())
		}
		return p.error_stmt('(${@FILE_LINE}) expected `FnExpr` but got `${fn_expr_resolved.type_name()}`',
			pos: start_pos
		)
	}

	mut fn_e := fn_expr_resolved as ast.FnExpr

	if is_pub && fn_e.foreign.present {
		return p.error_stmt('(${@FILE_LINE}) `\$foreign` functions can not be `pub`. Wrap them in a W function',
			pos: start_pos
		)
	}

	if !attributes.is_empty() || is_pub {
		fn_e.attributes = attributes
		fn_e.is_pub = is_pub
		p.ast.set_expr(fn_expr_id, fn_e)
	}

	// NOTE: special case when called immediately: `fn a() { return 24 }()` <- the tail "(<expr>)" is what we parse here.
	if p.check(.lpar) {
		return p.ast.make_stmt(ast.ExprStmt{
			pos:  start_pos
			expr: call_expr(mut p, fn_expr_id)
		})
	}
	// `fn () { ... }` (anonymous fn never used, assigned, called)
	if fn_e.is_anonymous && !p.check(.rcbr) {
		p.errors << p.make_w_error('anonymous fn literal is never used',
			pos:     start_pos
			details: w.Details{
				text: 'either assign it `f :: fn () { ... }` or call it `fn () { ... }()`'
			}
		)
	}

	decl_stmt := ast.DeclStmt{
		pos:      start_pos
		ident:    fn_e.ident
		scope_id: p.facts.cur_scope_id()
		value:    fn_expr_id
		hints:    decl_data.hints
		is_pub:   is_pub
	}

	return p.ast.make_stmt(decl_stmt)
}

pub fn (mut p Parser) struct_field_decl() !ast.StructField {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	mut cur := p.cur()
	start_pos := cur.pos()

	// `@<ident>` field name (e.g. `context.@allocator`)
	is_at := cur.kind == .at && p.peek(1).kind == .ident
	if is_at {
		p.next() // consume `@`
		cur = p.cur()
	}
	// NOTE: allows for keyword as struct field name(s) (e.g. `type`, `match`)
	if !(cur.kind == .ident || cur.kind.is_keyword()) {
		return error('(${@FILE_LINE}) expected struct field name, got "${cur.kind}"')
	}
	p.next()
	type := p.type()

	mut default_value := ast.ExprId(ast.c_nothing)
	if p.match(.assign) {
		p.state.in_field_default = true
		default_value = p.expr(.lowest)
		p.state.in_field_default = false
	}

	// trailing `@[...]` field attributes (`field int @[attr]`)
	for p.cur().kind == .at && p.peek(1).kind == .lsbr {
		p.attributes()!
	}
	field_attrs := p.take_attributes()

	p.match(.semicolon) // Allow trailing semicolons: `struct St { f1 int; f2 int }`

	return ast.StructField{
		pos:        start_pos
		ident:      if is_at { '@${cur.lexeme}' } else { cur.lexeme }
		type:       type
		default:    default_value
		attributes: field_attrs
	}
}

// parse_poly_param_decls parse (optional) `.<$N int, $T>` polymorphic parameter list
pub fn (mut p Parser) parse_poly_param_decls() []ast.PolyParamDecl {
	if !(p.cur().kind == .dot && p.peek(1).kind == .lt) {
		return []
	}
	p.next() // consume `.`
	p.next() // consume `<`
	mut params := []ast.PolyParamDecl{}
	for !p.done() {
		if !p.at_poly_param() {
			p.error('(${@FILE_LINE}) expected a `\$T` polymorphic parameter in the `.<...>` list, got "${p.cur().kind}"',
				pos: p.cur().pos()
			)
			break
		}
		p.next() // consume `$`
		name := p.cur().lexeme
		p.next() // single letter ident
		mut tpd := ast.PolyParamDecl{
			ident: name
		}
		if p.cur().kind !in [.comma, .gt, .right_shift, .ge]! {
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

// enum_decl_stmt parses `enum Name [as <type>] { field [= expr] ... }`
pub fn (mut p Parser) enum_decl_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	is_pub := p.take_is_pub()
	start_pos := p.cur().pos()
	p.expect(.key_enum) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse enum declaration statement ${err.msg()}',
			pos: start_pos
		)
	}
	mut ident := '<anon enum>'
	if p.match(.ident) {
		ident = p.peek(-1).lexeme
	} else {
		return p.error_stmt('(${@FILE_LINE}) anonymous enums are not supported',
			pos: p.cur().pos()
		)
	}
	p.register_foreign_type(ident) // `@[foreign: <lib>] enum <c_name>` for e.g. C lowercase names
	p.register_declared_type(ident)
	enum_attrs := p.take_attributes()
	poly_params := p.parse_poly_param_decls() // optional `.<$T>` polymorphic parameters

	// Parse optional `as <type>`
	mut as_type := w.Type.int
	if p.match(.key_as) {
		type_pos := p.cur().pos()
		if p.match(.ident) {
			as_type = w.typed_primitive_from(p.peek(-1).lexeme) or {
				return p.error_stmt('(${@FILE_LINE}) invalid enum backing type "${p.peek(-1).lexeme}": ${err.msg()}',
					pos: type_pos
				)
			}
			if as_type !in w.c_typed_primitives {
				return p.error_stmt('(${@FILE_LINE}) enum backing type must be an integer primitive, got "${as_type}"',
					pos: type_pos
				)
			}
		} else {
			return p.error_stmt('(${@FILE_LINE}) expected type after "as" in enum declaration',
				pos: type_pos
			)
		}
	}

	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of enum declaration statement body ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	mut hints := w.Hints.zero()
	hints.set(.const | .compile_time_const)
	p.state.decl_stack << DeclData{
		ident: ident
		hints: hints
	}
	defer {
		p.state.decl_stack.pop()
	}

	// empty bodied enum
	empty_rcbr := p.cur().pos()
	if p.match(.rcbr) {
		return p.ast.make_stmt(ast.EnumDeclStmt{
			pos:         start_pos.extend(empty_rcbr)
			ident:       ident
			scope_id:    p.facts.cur_scope_id()
			as_type:     as_type
			is_pub:      is_pub
			poly_params: poly_params
			attributes:  enum_attrs
			hints:       hints
		})
	}

	mut fields := []ast.EnumField{}

	mut rcbr := empty_rcbr
	for !p.done() {
		rcbr = p.cur().pos()
		if p.match(.rcbr) {
			break
		}

		field_pos := p.cur().pos()
		// NOTE: Allow keywords in enum field names (e.g. `.nil`, `.true`, `.return`)
		if !(p.cur().kind == .ident || p.cur().kind.is_keyword()) {
			return p.error_stmt('(${@FILE_LINE}) expected enum field name',
				pos: field_pos
			)
		}
		p.next()
		field_ident := p.peek(-1).lexeme
		mut value_expr := ast.ExprId(ast.c_nothing)

		// Check for `= <value>`
		if p.match(.assign) {
			value_expr = p.expr(.lowest)
		}

		fields << ast.EnumField{
			pos:   field_pos
			ident: field_ident
			value: value_expr
		}

		p.match(.semicolon) // Allow trailing semicolons: `enum E { a; b; c }`
	}

	decl_data := p.state.decl_stack.last()
	return p.ast.make_stmt(ast.EnumDeclStmt{
		pos:         start_pos.extend(rcbr)
		ident:       ident
		scope_id:    p.facts.cur_scope_id()
		as_type:     as_type
		is_pub:      is_pub
		fields:      fields
		poly_params: poly_params
		attributes:  enum_attrs
		hints:       decl_data.hints
	})
}

// alias_decl_stmt parses `alias <Name> = <type>`.
pub fn (mut p Parser) alias_decl_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	is_pub := p.take_is_pub()
	start_pos := p.cur().pos()
	p.expect(.key_alias) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse alias declaration statement ${err.msg()}',
			pos: start_pos
		)
	}
	mut ident := ''
	cur_tok := p.cur()
	if p.match(.ident) {
		ident = p.peek(-1).lexeme
	} else if w.is_complex_type_ident(cur_tok.lexeme) && p.match(cur_tok.kind) {
		ident = p.peek(-1).lexeme
	} else {
		return p.error_stmt('(${@FILE_LINE}) expected identifier after `alias`',
			pos: p.cur().pos()
		)
	}

	p.expect(.assign) or {
		return p.error_stmt('(${@FILE_LINE}) expected `=` after alias name in alias declaration statement ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	target_type := p.type()

	mut hints := w.Hints.zero()
	hints.set(.const | .compile_time_const)

	return p.ast.make_stmt(ast.AliasDeclStmt{
		pos:         start_pos
		ident:       ident
		scope_id:    p.facts.cur_scope_id()
		target_type: target_type
		is_pub:      is_pub
		hints:       hints
	})
}

pub fn (mut p Parser) semicolon_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	pos := p.cur().pos()
	p.expect(.semicolon) or { return p.error_stmt('(${@FILE_LINE}) ${err.msg()}', pos: pos) }
	return p.ast.make_stmt(ast.SemicolonStmt{
		pos: pos
	})
}

// module_path parses the `a`/`a.b.c` module path in `$import a.b.c` and return it.
fn (mut p Parser) module_path() !string {
	ident_tok := p.cur()
	p.expect(.ident) or { return error('expected module identifier: ${err.msg()}') }
	mut path := ident_tok.lexeme
	for p.match(.dot) {
		segment_tok := p.cur()
		p.expect(.ident) or {
			return error('`\$import x.y` supports only `.` separated identifiers')
		}
		path += '.${segment_tok.lexeme}' // TODO: this is inefficient string concat?
	}
	return path
}

pub fn (mut p Parser) comp_time_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	dollar_tok := p.cur()
	p.expect(.dollar) or {
		return p.error_stmt('(${@FILE_LINE}) parsing compile time statement failed: ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	tok := p.cur()
	start_pos := dollar_tok.pos().extend(tok.pos())

	p.expect(.ident) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse identifier of compile time statement: ${err.msg()}',
			pos: start_pos
		)
	}
	ident := tok.lexeme

	if ident == c_test_ident {
		return p.test_attributes_stmt(start_pos)
	}
	// dump(ident)
	compile_time_ident := w.CompileTimeIdent.from(ident) or {
		return p.error_stmt('(${@FILE_LINE}) unsupported compile time statement \$${ident}',
			pos: start_pos
		)
	}

	if compile_time_ident == .c {
		return p.c_block_stmt(start_pos)
	}

	if compile_time_ident == .flag {
		return p.error_stmt('(${@FILE_LINE}) `\$flag` is only valid inside a `\$c <lib> { ... }` block',
			pos:     start_pos
			details: w.Details{
				text: 'use `\$c <lib> { \$flag .c <text>; \$flag .ld <text>; #include <...> }` instead'
			}
		)
	}

	// Expression-level compile-time constructs: back up parser to before `$`
	// and parse as an ExprStmt wrapping a CompTimeExpr.
	if compile_time_ident in [.sizeof, .typeof, .to]! {
		p.index -= 2 // back to `$`
		expr := p.expr(.lowest)
		return p.ast.make_stmt(ast.ExprStmt{
			pos:  start_pos
			expr: expr
		})
	}

	stmt := match compile_time_ident {
		.if {
			p.comptime_if_stmt() // TODO: maybe just modify `p.if_stmt/0` ...
		}
		.for {
			p.comptime_for_stmt(start_pos)
		}
		.load, .code {
			expr_id := p.expr(.lowest)
			expr_resolved := p.ast.expr(expr_id)
			assert expr_resolved is ast.BasicLitExpr
				&& (expr_resolved as ast.BasicLitExpr).kind == .string
			p.ast.make_stmt(ast.ExprStmt{
				pos:  (expr_resolved as ast.BasicLitExpr).pos
				expr: expr_id
			})
		}
		.import {
			source_tok := p.cur()
			mut path := ''
			mut is_file_path := false
			mut alias := ''
			if source_tok.kind == .string {
				p.next()
				path = parse_string_expr_value(source_tok.lexeme)
				is_file_path = true
			} else {
				path = p.module_path() or { return p.error_stmt(err.msg(), pos: source_tok.pos()) }
				alias = path.all_after_last('.')
			}
			if p.match(.key_as) {
				alias_tok := p.cur()
				p.expect(.ident) or {
					return p.error_stmt('expected alias identifier after `as`', pos: alias_tok.pos())
				}
				alias = alias_tok.lexeme
			}
			if alias == '' {
				return p.error_stmt('`\$import` with a string path requires `as <alias>`',
					pos: source_tok.pos()
				)
			}
			if alias !in p.facts.all_imports {
				p.facts.all_imports << alias
			}
			import_stmt_id := p.ast.make_stmt(ast.ImportStmt{
				pos:          start_pos
				path:         path
				is_file_path: is_file_path
				alias:        alias
			})
			p.import_stmt_ids << import_stmt_id
			import_stmt_id
		}
		.println, .print, .eprintln, .eprint {
			expr_id := p.expr(.lowest)
			p.ast.make_stmt(ast.ExprStmt{
				pos:  start_pos
				expr: expr_id
			})
		}
		.error {
			expr_id := p.expr(.lowest)
			p.ast.make_stmt(ast.ExprStmt{
				pos:  start_pos
				expr: expr_id
			})
		}
		else {
			return p.error_stmt('(${@FILE_LINE}) unimplemented compile time statement \$${ident}',
				pos:     start_pos
				details: w.Details{
					text: '"${ident}" may or may not be under development, do not use it for now'
				}
			)
		}
	}
	if p.mode != .fmt {
		match compile_time_ident {
			.if {
				p.facts.stats.comptime.if_stmt++
			}
			.for {
				p.facts.stats.comptime.for_stmt++
			}
			.load {
				p.facts.stats.comptime.load_stmt++
			}
			.code {
				p.facts.stats.comptime.code_stmt++
			}
			.import {
				p.facts.stats.comptime.import_stmt++
			}
			.println, .print, .eprintln, .eprint {
				p.facts.stats.comptime.println_stmt++
			}
			.error {
				p.facts.stats.comptime.error_stmt++
			}
			.foreign {}
			.run, .system_library, .library, .sizeof, .offsetof, .flag, .c, .returned, .typeof,
			.to {}
		}
		if p.state.depth > 0 && p.state.decl_stack.len > 0 {
			mut decl_data := p.state.decl_stack.pop()
			decl_data.hints.clear(.compile_time_const)
			p.state.decl_stack << decl_data
		}
	}

	return p.ast.make_stmt(ast.CompTimeStmt{
		pos:      start_pos
		ident:    compile_time_ident
		stmt:     stmt
		scope_id: p.facts.cur_scope_id()
	})
}

// comptime_for_stmt parses `$for <ident> in <iterable> { ... }` (NOTE: no `$for` part).
fn (mut p Parser) comptime_for_stmt(start_pos w.Pos) ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	p.facts.scope_enter(ast.Stmt(ast.ForStmt{
		pos: start_pos
	}))
	defer {
		p.facts.scope_leave(p.ast.stmt($res()))
	}
	ident_tok := p.cur()
	p.expect(.ident) or {
		return p.error_stmt('(${@FILE_LINE}) `\$for` expects `\$for <ident> in <iterable> { ... }`: ${err.msg()}',
			pos: start_pos
		)
	}
	p.expect(.key_in) or {
		return p.error_stmt('(${@FILE_LINE}) expected `in` in `\$for`: ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	iterable := p.expr(.lowest)
	body_stmt := p.block_stmt(is_scoped: false)
	return p.ast.make_stmt(ast.ForStmt{
		pos:   start_pos
		cond:  iterable
		body:  body_stmt
		style: .for_in_array
		ident: ident_tok.lexeme
	})
}

// c_block_stmt parses a `$c <lib> { ... }` block.
// TODO: a bit messy since it is not real W syntax ...
fn (mut p Parser) c_block_stmt(start_pos w.Pos) ast.StmtId {
	lib_tok := p.cur()
	p.expect(.ident) or {
		return p.error_stmt('(${@FILE_LINE}) `\$c` expects `\$c <lib> { ... }`', pos: start_pos)
	}
	lib := lib_tok.lexeme
	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) `\$c ${lib}` expects a `{ ... }` block', pos: start_pos)
	}
	body_tok := p.cur()
	p.expect(.string) or {
		return p.error_stmt('(${@FILE_LINE}) `\$c ${lib}` block is missing its closing `}`',
			pos: start_pos
		)
	}
	if p.mode == .fmt {
		mut lines := []string{}
		for raw in body_tok.lexeme.split('\n') {
			line := raw.trim_space()
			if line != '' {
				lines << line
			}
		}
		return p.ast.make_stmt(ast.CBlockStmt{
			pos:   start_pos
			lib:   lib
			lines: lines
		})
	}
	p.c_block(lib, body_tok.lexeme, start_pos)
	return p.ast.make_stmt(ast.SemicolonStmt{
		pos: start_pos
	})
}

// c_block "parse" each line of a `$c <lib> { ... }` body as a `facts.CFlag`.
fn (mut p Parser) c_block(lib string, body string, pos w.Pos) {
	for raw in body.split('\n') {
		line := raw.trim_space()
		if line == '' || line.starts_with('//') {
			continue
		}
		if line.starts_with('\$flag') {
			rest := line[5..].trim_space()
			sp := rest.index(' ') or {
				p.error('(${@FILE_LINE}) `\$flag` in `\$c ${lib}` expects `.c` or `.ld` followed by text',
					pos: pos
				)
				continue
			}
			tag := rest[..sp].trim_left('.')
			text := rest[sp + 1..].trim_space()
			match tag {
				w.c_cflag_tag {
					p.facts.record_c_flag(.cflag, lib, text, pos)
				}
				w.c_ldflag_tag {
					p.facts.record_c_flag(.ldflag, lib, text, pos)
				}
				else {
					p.error('(${@FILE_LINE}) `\$flag` in `\$c ${lib}` must be `.c` or `.ld`, got `${rest[..sp]}`',
						pos: pos
					)
				}
			}
			continue
		}
		if line.starts_with('#') {
			p.facts.record_c_flag(.line, lib, line, pos)
			continue
		}
		p.error('(${@FILE_LINE}) unexpected entry in `\$c ${lib}` block: `${line}`',
			pos:     pos
			details: w.Details{
				text: 'a `\$c` block accepts only `#include`/`#define`/... lines and `\$flag .c`/`\$flag .ld`'
			}
		)
	}
}
