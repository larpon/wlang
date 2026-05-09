// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
import w.token
import w.types
import w.facts as _ { Facts, ScopeKey }

pub fn (mut p Parser) stmt() ast.StmtId {
	if p.skip() {
		return p.ast.make_stmt(ast.error_stmt('(${@FILE_LINE}) skip ${@FN}'))
	}

	tok := p.cur()

	return match tok.kind {
		.key_assert {
			p.assert_stmt()
		}
		.ident {
			peek_kind := p.peek(1).kind

			// ident := / :: / :<type>= / :<type>:
			if peek_kind in [.decl_assign, .colon_colon, .colon] {
				p.decl_stmt()
			} else if tok.lexeme in w.print_identifiers {
				p.print_stmt()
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

@[params]
pub struct BlockStmtConfig {
	is_scoped bool = true // == false; will act as a collection of statements, useful for reuse
}

// block_stmt parses code like `{ ... }`.
pub fn (mut p Parser) block_stmt(config BlockStmtConfig) ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	if p.skip() {
		return p.ast.make_stmt(ast.error_stmt('(${@FILE_LINE}) skip ${@FN}'))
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
	}))
	defer {
		p.facts.scope_leave(p.ast.stmt($res()))
	}
	scope_id := p.facts.cur_scope_id()

	// return early on empty body
	if p.match(.rcbr) {
		return p.ast.make_stmt(ast.BlockStmt{
			pos:       start_pos
			is_scoped: config.is_scoped
			scope_id:  scope_id
		})
	}
	mut body := []ast.StmtId{}
	for !p.done() {
		body << p.stmt()
		if p.match(.rcbr) {
			if body.len > 0 {
				last_stmt := p.ast.stmt(body.last())
				if last_stmt is ast.SemicolonStmt {
					body.delete_last()
				}
			}
			return p.ast.make_stmt(ast.BlockStmt{
				pos:       start_pos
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

	mut scope := p.facts.cur_scope()
	scope_id := scope.name

	mut hints := ast.Hints.zero()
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
			if symbol == ident.lexeme {
				return p.error_stmt('(${@FILE_LINE}) `\$foreign` symbol "${symbol}" matches the W identifier name. No need for the symbol (function or constant) name after the library name',
					pos: sym_tok.pos()
				)
			}
		}
		foreign = ast.Foreign{
			lib:    lib_tok.lexeme
			symbol: symbol
		}
	}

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

	decl_data = p.state.decl_stack.pop()
	if p.mode == .normal && foreign == none {
		if !value_expr.is_literal() && value_expr !is ast.CompTimeExpr {
			if value_expr is ast.BasicLitExpr
				&& value_expr.kind in [ast.BasicLitKind.string, .cstring] {
				if !value_expr.hints.has(.compile_time_const) {
					decl_data.hints.clear(.compile_time_const)
				}
			} else {
				decl_data.hints.clear(.compile_time_const)
			}
		}
	}

	decl_stmt := ast.DeclStmt{
		pos:      ident.pos()
		ident:    ident.lexeme
		scope_id: scope_id
		value:    value
		hints:    decl_data.hints
		foreign:  foreign
	}

	// Register non-function constants in the dependency solver
	if p.mode == .normal && p.state.depth == 0 {
		if value_expr !is ast.FnExpr {
			fqi := '${scope_id}.${ident.lexeme}'
			p.facts.solver.add_once(fqi, [])
		}
	}

	p.register_decl_stmt(decl_stmt, type_hint) or {
		return p.error_stmt('(${@FILE_LINE}) error while registering type of ${decl_stmt.ident}: ${err.msg()}`',
			pos: ident.pos()
		)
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
	expr := p.expr(.lowest)
	return p.ast.make_stmt(ast.AssertStmt{
		pos:  start_pos
		expr: expr
	})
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
	group_id := p.grouping()
	group_resolved := p.ast.expr(group_id)
	if group_resolved is ast.ErrorExpr {
		// TODO: "convert" the error by also deleting the ExprId it stems from?
		return p.ast.make_stmt(group_resolved.to_stmt())
	}
	group_expr := group_resolved as ast.GroupExpr
	return p.ast.make_stmt(ast.PrintStmt{
		pos:  start_pos
		kind: kind
		expr: group_expr.expr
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
	condition := p.expr(.lowest)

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
		pos:     start_pos
		is_expr: is_expr
		cond:    condition
		body:    body_stmt
		elseif:  elseif
		else:    else_stmt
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

	case_expr_pos := p.cur().pos()
	case_expr := p.expr(.lowest)
	case_expr_body := p.block_stmt()

	first_cond := p.ast.make_expr(ast.InfixExpr{
		pos:      case_expr_pos
		left:     match_expr
		operator: token.make(.eq, '==', case_expr_pos)
		right:    case_expr
	})

	// Parse remaining cases as else-if branches
	mut elseif := []ast.ElseIf{}
	for !p.done() && p.cur().kind != .rcbr && p.cur().kind != .key_else {
		elseif_pos := p.cur().pos()
		elseif_val := p.expr(.lowest)
		elseif_body := p.block_stmt()

		elseif_cond := p.ast.make_expr(ast.InfixExpr{
			pos:      elseif_pos
			left:     match_expr
			operator: token.make(.eq, '==', elseif_pos)
			right:    elseif_val
		})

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
	is_for_in := p.cur().kind == .ident && p.peek(1).kind in [.key_in, .comma]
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
			p.register_for_in_idents(.for_in_range, val_ident, '', start_expr)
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
		p.register_for_in_idents(.for_in_array, val_ident, key_ident, start_expr)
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
	init := p.stmt()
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

// register_for_in_idents registers value (and optionally key) type(s) in for-in loops.
// This ensures types are known inside the loop body.
// NOTE: Done like this since `parse_types` is only top-level.
fn (mut p Parser) register_for_in_idents(style ast.LoopStyle, val_ident string, key_ident string, iter_expr ast.ExprId) {
	mut scope := p.facts.scope(p.facts.key)
	if key_ident != '' && key_ident != w.c_ignore_ident && scope.find(key_ident) == none {
		scope.insert(key_ident, types.Var{
			ident: key_ident
			type:  types.primitive(.int)
		}) or {}
	}
	if val_ident == '' || val_ident == w.c_ignore_ident {
		return
	}
	if scope.find(val_ident) != none {
		return
	}
	val_type := match style {
		.for_in_range {
			types.Type(types.primitive(.int))
		}
		.for_in_array {
			expr := p.ast.expr(iter_expr)
			match expr {
				ast.ArrayInitExpr {
					expr.type
				}
				ast.IdentExpr {
					var_opt, _ := p.facts.find_var(expr.value, ScopeKey.from_id(expr.scope_id))
					if v := var_opt {
						if v.type is types.Array {
							v.type.value_type
						}
					}
					return
				}
				else {
					return
				}
			}
		}
		.for, .while {
			return
		}
	}
	scope.insert(val_ident, types.Var{
		ident: val_ident
		type:  val_type
	}) or {}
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
	})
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

// struct_decl_stmt parses `struct Name <{fields}>`
pub fn (mut p Parser) struct_decl_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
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

	if p.mode == .normal {
		if p.state.depth == 0 {
			fqi := '${p.facts.cur_scope_id()}.${ident}'
			p.facts.solver.add_once(fqi, [])
		}
	}

	mut st := types.Struct{
		ident: ident
	}

	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of struct declaration statement body ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	mut hints := ast.Hints.zero()
	hints.set(.const | .compile_time_const)
	p.state.decl_stack << DeclData{
		ident: ident
		hints: hints
	}
	defer {
		p.state.decl_stack.pop()
	}

	mut scope := p.scope()
	// empty bodied struct
	if p.match(.rcbr) {
		if p.mode == .types && p.state.types_pass == 1 {
			type_obj, _ := p.facts.find_type(ident, p.facts.key)
			if type_obj == none {
				p.facts.scope(ScopeKey.from_id('${scope.name}.${ident}'))
				scope.insert(ident, types.Type(st)) or { panic(err) }
			} else {
				scope.update(ident, types.Type(st)) or { panic(err) }
			}
		}

		return p.ast.make_stmt(ast.UnionOrStructDeclStmt{
			pos:      start_pos
			ident:    ident
			scope_id: p.facts.cur_scope_id()
			hints:    hints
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
		st.fields << field.type()
		if p.match(.rcbr) {
			if p.mode == .types && p.state.types_pass == 1 {
				type_obj, _ := p.facts.find_type(ident, p.facts.key)
				if type_obj == none {
					p.facts.scope(ScopeKey.from_id('${scope.name}.${ident}'))
					scope.insert(ident, types.Type(st)) or { panic(err) }
				} else {
					scope.update(ident, types.Type(st)) or { panic(err) }
				}
			}
			decl_data := p.state.decl_stack.last()
			return p.ast.make_stmt(ast.UnionOrStructDeclStmt{
				pos:      start_pos
				ident:    ident
				scope_id: p.facts.cur_scope_id()
				fields:   fields
				hints:    decl_data.hints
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

	if p.mode == .normal {
		if p.state.depth == 0 {
			fqi := '${p.facts.cur_scope_id()}.${ident}'
			p.facts.solver.add_once(fqi, [])
		}
	}

	mut ut := types.Union{
		ident: ident
	}

	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of union declaration statement body ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	mut hints := ast.Hints.zero()
	hints.set(.const | .compile_time_const)
	p.state.decl_stack << DeclData{
		ident: ident
		hints: hints
	}
	defer {
		p.state.decl_stack.pop()
	}

	mut scope := p.scope()
	// empty bodied union
	if p.match(.rcbr) {
		if p.mode == .types && p.state.types_pass == 1 {
			type_obj, _ := p.facts.find_type(ident, p.facts.key)
			if type_obj == none {
				p.facts.scope(ScopeKey.from_id('${scope.name}.${ident}'))
				scope.insert(ident, types.Type(ut)) or { panic(err) }
			} else {
				scope.update(ident, types.Type(ut)) or { panic(err) }
			}
		}

		return p.ast.make_stmt(ast.UnionOrStructDeclStmt{
			pos:      start_pos
			ident:    ident
			scope_id: p.facts.cur_scope_id()
			is_union: true
			hints:    hints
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
		ut.fields << field.type()
		if p.match(.rcbr) {
			if p.mode == .types && p.state.types_pass == 1 {
				type_obj, _ := p.facts.find_type(ident, p.facts.key)
				if type_obj == none {
					p.facts.scope(ScopeKey.from_id('${scope.name}.${ident}'))
					scope.insert(ident, types.Type(ut)) or { panic(err) }
				} else {
					scope.update(ident, types.Type(ut)) or { panic(err) }
				}
			}
			decl_data := p.state.decl_stack.last()
			return p.ast.make_stmt(ast.UnionOrStructDeclStmt{
				pos:      start_pos
				ident:    ident
				scope_id: p.facts.cur_scope_id()
				is_union: true
				fields:   fields
				hints:    decl_data.hints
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

	mut hints := ast.Hints.zero()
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

	fn_e := fn_expr_resolved as ast.FnExpr

	// NOTE: special case when called immediately: `fn a() { return 24 }()` <- the tail "(<expr>)" is what we parse here.
	if p.check(.lpar) {
		return p.ast.make_stmt(ast.ExprStmt{
			pos:  start_pos
			expr: call_expr(mut p, fn_expr_id)
		})
	}

	decl_stmt := ast.DeclStmt{
		pos:      start_pos
		ident:    fn_e.ident
		scope_id: p.facts.cur_scope_id()
		value:    fn_expr_id
		hints:    decl_data.hints
	}

	p.register_decl_stmt(decl_stmt, types.c_type_unknown) or {
		return p.error_stmt('(${@FILE_LINE}) error while registering type of ${decl_stmt.ident}: ${err.msg()}`',
			pos: start_pos
		)
	}

	return p.ast.make_stmt(decl_stmt)
}

pub fn (mut p Parser) struct_field_decl() !ast.StructField {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	cur := p.cur()
	start_pos := cur.pos()

	p.expect(.ident) or { return error('(${@FILE_LINE}) ${err.msg()}') }
	type := p.type()

	mut default_value := ast.ExprId(ast.c_nothing)
	if p.match(.assign) {
		if p.mode == .types {
			// Raise skip depth limit so p.expr()'s p.skip() doesn't
			// consume remaining struct fields (skip triggers on depth > limit).
			p.state.depth_limit++
			default_value = p.expr(.lowest)
			p.state.depth_limit--
		} else {
			default_value = p.expr(.lowest)
		}
	}

	p.match(.semicolon) // Allow trailing semicolons: `struct St { f1 int; f2 int }`

	return ast.StructField{
		pos:     start_pos
		ident:   cur.lexeme
		type:    type
		default: default_value
	}
}

// enum_decl_stmt parses `enum Name [as <type>] { field [= expr] ... }`
pub fn (mut p Parser) enum_decl_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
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

	// Parse optional `as <type>`
	mut as_type := w.Type.int
	if p.match(.key_as) {
		type_pos := p.cur().pos()
		if p.match(.ident) {
			as_type = w.Type.from(p.peek(-1).lexeme) or {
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

	if p.mode == .normal {
		if p.state.depth == 0 {
			fqi := '${p.facts.cur_scope_id()}.${ident}'
			p.facts.solver.add_once(fqi, [])
		}
	}

	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) error parsing start of enum declaration statement body ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	mut hints := ast.Hints.zero()
	hints.set(.const | .compile_time_const)
	p.state.decl_stack << DeclData{
		ident: ident
		hints: hints
	}
	defer {
		p.state.decl_stack.pop()
	}

	mut scope := p.scope()
	mut enum_type := types.Enum{
		ident:   ident
		as_type: as_type
	}

	// empty bodied enum
	if p.match(.rcbr) {
		if p.mode == .types && p.state.types_pass == 1 {
			type_obj, _ := p.facts.find_type(ident, p.facts.key)
			if type_obj == none {
				p.facts.scope(ScopeKey.from_id('${scope.name}.${ident}'))
				scope.insert(ident, types.Type(enum_type)) or { panic(err) }
			} else {
				scope.update(ident, types.Type(enum_type)) or { panic(err) }
			}
		}

		return p.ast.make_stmt(ast.EnumDeclStmt{
			pos:      start_pos
			ident:    ident
			scope_id: p.facts.cur_scope_id()
			as_type:  as_type
			hints:    hints
		})
	}

	mut fields := []ast.EnumField{}
	mut running_value := i64(0)
	mut field_values := map[string]i64{}

	for !p.done() {
		if p.match(.rcbr) {
			break
		}

		field_pos := p.cur().pos()
		if !p.match(.ident) {
			return p.error_stmt('(${@FILE_LINE}) expected enum field name',
				pos: field_pos
			)
		}
		field_ident := p.peek(-1).lexeme
		mut value_expr := ast.ExprId(ast.c_nothing)

		// Check for `= <value>`
		if p.match(.assign) {
			if p.mode == .types && p.state.types_pass == 1 {
				// During types pass, resolve values directly from tokens without calling p.expr()
				// since the parser doesn't fully parse expressions in types mode.
				if p.check(.number) {
					// Integer literal: `= 1`, `= 500`
					running_value = p.cur().lexeme.i64()
					p.next()
				} else if p.check(.dot) && p.peek(1).kind == .ident {
					// Shorthand `.field` for own field: `= .three`
					p.next() // skip dot
					ref_ident := p.cur().lexeme
					p.next() // skip ident
					if ref_ident in field_values {
						running_value = field_values[ref_ident]
					} else {
						return p.error_stmt('(${@FILE_LINE}) unknown enum field ".${ref_ident}" referenced in enum "${ident}"',
							pos: field_pos
						)
					}
				} else if p.check(.ident) && p.peek(1).kind == .dot && p.peek(2).kind == .ident {
					// OtherEnum.field: `= OtherEnum.val`
					other_ident := p.cur().lexeme
					p.next() // skip ident
					p.next() // skip dot
					other_field_ident := p.cur().lexeme
					p.next() // skip field ident
					other_type_opt, _ := p.facts.find_type(other_ident, p.facts.key)
					if other_type := other_type_opt {
						if other_type is types.Enum {
							other_field := other_type.get_field(other_field_ident) or {
								return p.error_stmt('(${@FILE_LINE}) enum "${other_ident}" has no field "${other_field_ident}"',
									pos: field_pos
								)
							}
							running_value = other_field.value
						} else {
							return p.error_stmt('(${@FILE_LINE}) "${other_ident}" is not an enum type',
								pos: field_pos
							)
						}
					} else {
						return p.error_stmt('(${@FILE_LINE}) unknown type "${other_ident}" in enum field value',
							pos: field_pos
						)
					}
				} else if p.check(.ident) {
					// Reference to own previous field: `= three`
					ref_ident := p.cur().lexeme
					p.next()
					if ref_ident in field_values {
						running_value = field_values[ref_ident]
					} else {
						return p.error_stmt('(${@FILE_LINE}) unknown enum field "${ref_ident}" referenced in enum "${ident}"',
							pos: field_pos
						)
					}
				} else {
					panic('TODO: (${@FILE_LINE}) unsupported enum field value expression during types pass')
				}
			} else {
				value_expr = p.expr(.lowest)
			}
		}

		field_values[field_ident] = running_value
		enum_type.fields << types.EnumField{
			ident: field_ident
			value: running_value
		}
		fields << ast.EnumField{
			pos:   field_pos
			ident: field_ident
			value: value_expr
		}
		running_value++

		p.match(.semicolon) // Allow trailing semicolons: `enum E { a; b; c }`
	}

	if p.mode == .types && p.state.types_pass == 1 {
		type_obj, _ := p.facts.find_type(ident, p.facts.key)
		if type_obj == none {
			p.facts.scope(ScopeKey.from_id('${scope.name}.${ident}'))
			scope.insert(ident, types.Type(enum_type)) or { panic(err) }
		} else {
			scope.update(ident, types.Type(enum_type)) or { panic(err) }
		}
	}

	decl_data := p.state.decl_stack.last()
	return p.ast.make_stmt(ast.EnumDeclStmt{
		pos:      start_pos
		ident:    ident
		scope_id: p.facts.cur_scope_id()
		as_type:  as_type
		fields:   fields
		hints:    decl_data.hints
	})
}

// alias_decl_stmt parses `alias <Name> = <type>`.
pub fn (mut p Parser) alias_decl_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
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

	if p.mode == .normal {
		if p.state.depth == 0 {
			fqi := '${p.facts.cur_scope_id()}.${ident}'
			p.facts.solver.add_once(fqi, [])
		}
	}

	mut hints := ast.Hints.zero()
	hints.set(.const | .compile_time_const)

	mut scope := p.scope()
	alias_type := types.Alias{
		ident:       ident
		target_type: target_type
	}
	if p.mode == .types && p.state.types_pass == 1 {
		type_obj, _ := p.facts.find_type(ident, p.facts.key)
		if type_obj == none {
			p.facts.scope(ScopeKey.from_id('${scope.name}.${ident}'))
			scope.insert(ident, types.Type(alias_type)) or { panic(err) }
		}
	}

	return p.ast.make_stmt(ast.AliasDeclStmt{
		pos:         start_pos
		ident:       ident
		scope_id:    p.facts.cur_scope_id()
		target_type: target_type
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

pub fn (mut p Parser) comp_time_stmt() ast.StmtId {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}

	p.expect(.dollar) or {
		return p.error_stmt('(${@FILE_LINE}) parsing compile time statement failed: ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	tok := p.cur()
	start_pos := tok.pos()

	p.expect(.ident) or {
		return p.error_stmt('(${@FILE_LINE}) could not parse identifier of compile time statement: ${err.msg()}',
			pos: start_pos
		)
	}
	ident := tok.lexeme

	// dump(ident)
	compile_time_ident := w.CompileTimeIdent.from(ident) or {
		// TODO: add error test
		return p.error_stmt('(${@FILE_LINE}) unsupported compile time statement \$${ident}',
			pos: start_pos
		)
	}

	// Expression-level compile-time constructs: back up parser to before `$`
	// and parse as an ExprStmt wrapping a CompTimeExpr.
	if compile_time_ident == .sizeof {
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
		.load {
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
			source_id := p.expr(.lowest)
			source_resolved := p.ast.expr(source_id)

			mut alias := ''
			if source_resolved is ast.IdentExpr {
				alias = (source_resolved as ast.IdentExpr).value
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
					pos: (source_resolved as ast.BasicLitExpr).pos
				)
			}
			if p.mode == .normal {
				if alias !in p.facts.stats.all_imports {
					p.facts.stats.all_imports << alias
				}
			}
			p.ast.make_stmt(ast.ImportStmt{
				pos:    start_pos
				source: source_id
				alias:  alias
			})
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
	if p.mode == .normal {
		match compile_time_ident {
			.if { p.facts.stats.comptime.if_stmt++ }
			.load { p.facts.stats.comptime.load_stmt++ }
			.import { p.facts.stats.comptime.import_stmt++ }
			.println, .print, .eprintln, .eprint { p.facts.stats.comptime.println_stmt++ }
			.error { p.facts.stats.comptime.error_stmt++ }
			.foreign {}
			.run, .system_library, .library, .sizeof {}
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

fn (mut p Parser) register_decl_stmt(decl_stmt ast.DeclStmt, type_hint types.Type) ! {
	mut facts := p.facts
	mut scope := facts.scope(facts.key)

	var_ident := decl_stmt.ident
	var_value := decl_stmt.value // ExprId
	var_value_expr := p.ast.expr(var_value) // resolved Expr

	// NOTE: top-level literals, e.g `x :: 42`, can be registered early
	if p.mode == .types && p.state.types_pass == 1 {
		// Type hints are hints given by the user via `x :<type>: y` or `x :<type>= y`
		if !type_hint.is_unknown() {
			mut var := types.Var{
				ident: var_ident
				type:  type_hint
			}
			if foreign := decl_stmt.foreign {
				lib_var, _ := p.facts.find_var_or_error(foreign.lib, facts.key) or {
					return error('(${@FILE_LINE}) `\$foreign ${foreign.lib}` for "${var_ident}": library not declared via `\$system_library` / `\$library`: ${err.msg()}')
				}
				if lib_var.type !is types.FFILib {
					return error('(${@FILE_LINE}) `\$foreign ${foreign.lib}` for "${var_ident}": "${foreign.lib}" is not an FFI library')
				}
				var.foreign = types.Foreign{
					type:   lib_var.type
					symbol: foreign.symbol
				}
			}
			scope.insert(var_ident, var) or {
				return error('(${@FILE_LINE}) error inserting type hint "${type_hint.ident()}" for "${var_ident}": ${err.msg()}')
			}
			return
		}

		if var_value_expr.is_literal() {
			var_obj, var_scope := p.facts.find_var(var_ident, facts.key)
			if var_obj == none {
				scope.insert(var_ident, types.Var{
					ident: var_ident
					type:  p.infer_default_type_from_expr(var_value_expr)
				}) or { panic(err) }
			} else {
				return error('(${@FILE_LINE}) error "${var_ident}" already registered in scope ${var_scope.name}')
			}
		} else {
			match var_value_expr {
				ast.IdentExpr {
					var_obj, var_scope := p.facts.find_var(var_ident, facts.key)
					if var_obj == none {
						ident := var_value_expr.value
						ident_var, ident_scope_def := facts.find_var(ident, facts.key)
						if ident_var != none {
							var := types.Var{
								ident: var_ident
								type:  types.TRef{
									scope_id: ident_scope_def.name
									ident:    ident_var.ident
								}
							}
							scope.insert(var_ident, var) or {
								return error('(${@FILE_LINE}) error inserting IdentExpr to scope "${var_ident}": ${err.msg()}')
							}
						}
					} else {
						return error('(${@FILE_LINE}) error "${var_ident}" (IdentExpr) already registered in scope ${var_scope.name}')
					}
				}
				ast.InfixExpr {
					left_expr := var_value_expr.left_most(p.ast)
					if left_expr.is_literal() {
						var_obj, var_scope := p.facts.find_var(var_ident, facts.key)
						if var_obj == none {
							scope.insert(var_ident, types.Var{
								ident: var_ident
								type:  p.infer_default_type_from_expr(left_expr)
							}) or { panic(err) }
						} else {
							return error('(${@FILE_LINE}) error "${var_ident}" (InfixExpr.left) already registered in scope ${var_scope.name}')
						}
					} else {
						match left_expr {
							ast.PrefixExpr {
								right_expr := p.ast.expr(left_expr.right)
								if right_expr.is_literal() {
									var_obj, var_scope := p.facts.find_var(var_ident,
										facts.key)
									if var_obj == none {
										scope.insert(var_ident, types.Var{
											ident: var_ident
											type:  p.infer_default_type_from_expr(right_expr)
										}) or { panic(err) }
									} else {
										return error('(${@FILE_LINE}) error "${var_ident}" (InfixExpr.left.PrefixExpr) already registered in scope ${var_scope.name}')
									}
								}
							}
							ast.CastExpr {
								// For example: `x :: i32(666) + 1 - 1 * 1`
								var_obj, var_scope := p.facts.find_var(var_ident, facts.key)
								if var_obj == none {
									scope.insert(var_ident, types.Var{
										ident: var_ident
										type:  left_expr.type
									}) or { panic(err) }
								} else {
									return error('(${@FILE_LINE}) error "${var_ident}" (InfixExpr.left.CastExpr) already registered in scope ${var_scope.name}')
								}
							}
							else {}
						}
					}
				}
				ast.PrefixExpr {
					right := var_value_expr.right // ExprId
					right_expr := p.ast.expr(right)
					if right_expr.is_literal() {
						var_obj, var_scope := p.facts.find_var(var_ident, facts.key)
						if var_obj == none {
							scope.insert(var_ident, types.Var{
								ident: var_ident
								type:  p.infer_default_type_from_expr(right_expr)
							}) or { panic(err) }
						} else {
							return error('(${@FILE_LINE}) error "${var_ident}" (PrefixExpr) already registered in scope ${var_scope.name}')
						}
					} else if var_value_expr.operator.kind == .amp {
						if right_expr is ast.UnionOrStructInitExpr {
							struct_ident := right_expr.type_ident
							type_type, scope_def := p.facts.find_type_or_error(struct_ident,
								facts.key) or { return }
							if type_type is types.Struct || type_type is types.Union {
								var_obj, _ := p.facts.find_var(var_ident, facts.key)
								if var_obj == none {
									scope.insert(var_ident, types.Var{
										ident: var_ident
										type:  types.Pointer{
											type: types.TRef{
												scope_id: scope_def.name
												ident:    struct_ident
											}
										}
									}) or { panic(err) }
								}
							}
						}
					}
				}
				ast.CompTimeExpr {
					if var_value_expr.ident == .system_library {
						inner_expr := p.ast.expr(var_value_expr.expr)
						str_expr := (inner_expr as ast.BasicLitExpr)
						scope.insert(var_ident, types.Var{
							ident: var_ident
							type:  types.FFILib{
								lib:  str_expr.value
								type: .system
							}
						}) or {
							$if todo ? {
								eprintln('TODO: handle duplicate system_library "${var_ident}": ${err.msg()}')
							}
						}
					} else if var_value_expr.ident == .library {
						inner_expr := p.ast.expr(var_value_expr.expr)
						str_expr := (inner_expr as ast.BasicLitExpr)
						scope.insert(var_ident, types.Var{
							ident: var_ident
							type:  types.FFILib{
								lib:  str_expr.value
								type: .user
							}
						}) or {
							$if todo ? {
								eprintln('TODO: handle duplicate library "${var_ident}": ${err.msg()}')
							}
						}
					}
				}
				ast.ArrayInitExpr {
					if scope.find(var_ident) == none {
						scope.insert(var_ident, types.Var{
							ident: var_ident
							type:  types.Array{
								value_type: var_value_expr.type
							}
						}) or {
							return error('(${@FILE_LINE}) error inserting "${var_ident}" (ArrayInitExpr) to scope "${scope.name}": ${err.msg()}')
						}
					}
				}
				ast.CastExpr {
					if scope.find(var_ident) == none {
						scope.insert(var_ident, types.Var{
							ident: var_ident
							type:  var_value_expr.type
						}) or {
							return error('(${@FILE_LINE}) error inserting "${var_ident}" (CastExpr) to scope "${scope.name}": ${err.msg()}')
						}
					}
				}
				else {
					// panic('(${@FILE_LINE}) error "${var_ident}" (${var_value_expr.type_name()}) not handled yet in scope ${scope.name}')
				}
			}
		}
	}

	if p.mode != .normal {
		return
	}

	// Prioritize type hints via `x :<type>: y` or `x :<type>= y`
	if !type_hint.is_unknown() {
		if scope.find(var_ident) == none {
			scope.insert(var_ident, types.Var{
				ident: var_ident
				type:  type_hint
			}) or {
				return error('(${@FILE_LINE}) error inserting type hint "${type_hint.ident()}" for "${var_ident}": ${err.msg()}')
			}
		}
		return
	}

	mut type_opt, _ := facts.find_type(var_ident, facts.key)
	if type_opt != none {
		if type_opt is types.FnType {
			// NOTE: function types are handled in p.fn_expr ...
			return
		}
		return error('(${@FILE_LINE}) variable "${var_ident}" already declared as type "${type_opt.type_name()}"')
	}

	// x := <type ident>{[key: <expr>]}
	match var_value_expr {
		ast.UnionOrStructInitExpr {
			struct_ident := var_value_expr.type_ident
			type_type, scope_def := facts.find_type_or_error(struct_ident, facts.key) or {
				$if todo ? {
					eprintln('TODO: (${@FILE_LINE}) this should never happen - all types should have been resolved at this point, but "${struct_ident}" was not? Is it inside a comptime construct?')
				}
				return
			}
			assert type_type is types.Struct || type_type is types.Union
			var := types.Var{
				ident: var_ident
				type:  types.TRef{
					scope_id: scope_def.name
					ident:    struct_ident
				}
			}
			scope.insert(var_ident, var) or {
				return error('(${@FILE_LINE}) error inserting "${var_ident}" (UnionOrStructInitExpr) to scope "${scope.name}": ${err.msg()}')
			}
		}
		ast.ArrayInitExpr {
			if scope.find(var_ident) == none {
				scope.insert(var_ident, types.Var{
					ident: var_ident
					type:  types.Array{
						value_type: var_value_expr.type
					}
				}) or {
					return error('(${@FILE_LINE}) error inserting "${var_ident}" (ArrayInitExpr) to scope "${scope.name}": ${err.msg()}')
				}
			}
		}
		ast.FnExpr {
			if !var_value_expr.is_method {
				var := types.Var{
					ident: var_ident
					type:  var_value_expr.type()
				}
				scope.insert(var_ident, var) or {
					return error('(${@FILE_LINE}) error inserting "${var_ident}" (FnExpr) to scope "${scope.name}": ${err.msg()}')
				}
			}
		}
		ast.CallExpr {
			callee_expr := p.ast.expr(var_value_expr.callee)
			match callee_expr {
				ast.IdentExpr {
					ident := callee_expr.value
					type_type, _ := facts.find_type_or_error(ident, facts.key) or {
						$if todo ? {
							eprintln('TODO: (${@FILE_LINE}) could not get type of ident "${ident}", that is a sign of incomplete type parsing: ${err.msg()}.
This is probably OK if it is something guarded by compile time logic like:
* if "${ident}" is a module
* if "${ident}" is not yet loaded via a `\$load \'...\'` statement')
						}
						return
					}
					match type_type {
						types.FnType {
							if fn_rt := type_type.return_type {
								var := types.Var{
									ident: var_ident
									type:  fn_rt
								}
								if scope.find(var_ident) == none {
									scope.insert(var_ident, var) or {
										return error('(${@FILE_LINE}) error inserting "${var_ident}" (CallExpr.callee FnType) to scope "${scope.name}": ${err.msg()}')
									}
								}
							} else {
								return error('(${@FILE_LINE}) error function "${ident}" does not return anything and a result can not be assigned to "${var_ident}"')
							}
						}
						types.Alias {
							// `MyInt(42)` where `MyInt` is an `alias` cast, not a fn call
							if scope.find(var_ident) == none {
								scope.insert(var_ident, types.Var{
									ident: var_ident
									type:  type_type
								}) or {
									return error('(${@FILE_LINE}) error inserting "${var_ident}" (CallExpr.callee Alias) to scope "${scope.name}": ${err.msg()}')
								}
							}
						}
						else {
							return error('(${@FILE_LINE}) error "${ident}" is a ${type_type.type_name().all_after_last('.')}; cannot be called or cast')
						}
					}
				}
				ast.MemberExpr {
					// Identify `s` in `s :: mod.make_summer()` where `make_summer()` returns an `enum` or `struct`
					left_expr := p.ast.expr(callee_expr.left)
					if left_expr is ast.IdentExpr {
						module_ident := left_expr.value
						fn_ident := callee_expr.ident
						if module_ident in p.facts.stats.all_imports {
							module_scope_key := ScopeKey.from_id(w.c_global_ident + '.' +
								module_ident)
							mod_fn_type, _ := facts.find_type(fn_ident, module_scope_key)
							if fn_type_opt := mod_fn_type {
								if fn_type_opt is types.FnType {
									if fn_rt := fn_type_opt.return_type {
										if scope.find(var_ident) == none {
											scope.insert(var_ident, types.Var{
												ident: var_ident
												type:  fn_rt
											}) or {
												return error('(${@FILE_LINE}) error inserting "${var_ident}" (CallExpr.MemberExpr) to scope "${scope.name}": ${err.msg()}')
											}
										}
									}
								}
							}
						}
					}
				}
				else {}
			}
		}
		ast.InfixExpr {
			left := var_value_expr.left // ExprId
			left_expr := p.ast.expr(left)
			match left_expr {
				ast.IdentExpr {
					ident := left_expr.value
					var_type, _ := facts.find_var_or_error(ident, facts.key) or {
						return error('(${@FILE_LINE}) could not get type of ident "${ident}", that is a sign of incomplete type parsing: ${err.msg()}')
					}
					var := types.Var{
						ident: var_ident
						type:  var_type.type
					}
					scope.insert(var_ident, var) or {
						return error('(${@FILE_LINE}) error inserting "${var_ident}" (InfixExpr.left) to scope "${scope.name}": ${err.msg()}')
					}
				}
				else {
					// e.g. `x := 1 << 5`
					if left_expr.is_literal() && scope.find(var_ident) == none {
						inferred := p.infer_default_type_from_expr(left_expr)
						if !inferred.is_unknown() {
							scope.insert(var_ident, types.Var{
								ident: var_ident
								type:  inferred
							}) or {
								return error('(${@FILE_LINE}) error inserting "${var_ident}" (InfixExpr.left inferred) to scope "${scope.name}": ${err.msg()}')
							}
						}
					}
				}
			}
		}
		ast.MemberExpr {
			left := var_value_expr.left // ExprId
			left_expr := p.ast.expr(left)
			if left_expr is ast.IdentExpr {
				ident := left_expr.value
				if ident in p.facts.stats.all_imports {
					// NOTE: modules are not imported yet
					$if todo ? {
						eprintln('TODO: (${@FILE_LINE}) type of ident "${ident}", is an import and should be dealt with after imports? Variable "${var_ident}" in scope "${var_value_expr.scope_id}"...')
					}
					return
				}
				// Check if ident is an enum type (e.g. `t :: Type.circle`)
				enum_type_opt, enum_type_scope := facts.find_type(ident, facts.key)
				if enum_type_obj := enum_type_opt {
					if enum_type_obj is types.Enum {
						var := types.Var{
							ident: var_ident
							type:  types.TRef{
								scope_id: enum_type_scope.name
								ident:    enum_type_obj.ident
							}
						}
						scope.insert(var_ident, var) or {
							return error('(${@FILE_LINE}) error inserting "${var_ident}" (MemberExpr enum) to scope "${scope.name}": ${err.msg()}')
						}
						return
					}
				}

				var_type, var_scope := facts.find_var_or_error(ident, facts.key) or {
					$if todo ? {
						eprintln('TODO: (${@FILE_LINE}) this should never happen - all types should have been resolved at this point, but "${ident}" was not? Is it inside a comptime construct?')
					}
					return
				}

				if var_type.type is types.Struct {
					var := types.Var{
						ident: var_ident
						type:  types.TRef{
							scope_id: var_scope.name
							ident:    var_type.type.ident
						}
					}
					scope.insert(var_ident, var) or {
						return error('(${@FILE_LINE}) error inserting "${var_ident}" (MemberExpr.left) to scope "${scope.name}": ${err.msg()}')
					}
				} else {
					return error('TODO: (${@FILE_LINE}) error ... needs more work')
				}
			} else if left_expr is ast.MemberExpr {
				// module-qualified value e.g. `mod.Enum.value`
				leftmost := var_value_expr.left_most(p.ast)
				if leftmost is ast.IdentExpr && leftmost.value in p.facts.stats.all_imports {
					return
				}
				return error('TODO: (${@FILE_LINE}) error anything other than MemberExpr.left.IdentExpr needs more work')
			} else if left_expr is ast.CallExpr {
				// Handle `x := some_fn(...).field`
				callee_expr := p.ast.expr(left_expr.callee)
				if callee_expr is ast.IdentExpr {
					fn_type_opt, _ := facts.find_type(callee_expr.value, facts.key)
					if fn_type := fn_type_opt {
						if fn_type is types.FnType {
							if ret_type := fn_type.return_type {
								resolved := facts.resolve_type(ret_type, facts.key, ptr: true)
								field_ident := var_value_expr.ident
								if resolved is types.Struct && resolved.has_field(field_ident) {
									scope.insert(var_ident, types.Var{
										ident: var_ident
										type:  resolved.get_field_type(field_ident)
									}) or {
										return error('(${@FILE_LINE}) error inserting "${var_ident}" (MemberExpr.CallExpr) to scope "${scope.name}": ${err.msg()}')
									}
									return
								}
								if resolved is types.Union && resolved.has_field(field_ident) {
									scope.insert(var_ident, types.Var{
										ident: var_ident
										type:  resolved.get_field_type(field_ident)
									}) or {
										return error('(${@FILE_LINE}) error inserting "${var_ident}" (MemberExpr.CallExpr) to scope "${scope.name}": ${err.msg()}')
									}
									return
								}
							}
						}
					}
				}
				fn_name := p.facts.call_expr_fn_name(p.ast, left_expr)
				return error('TODO: (${@FILE_LINE}) could not resolve return type for `${fn_name}(...).${var_value_expr.ident}` decl value')
			} else {
				return error('TODO: (${@FILE_LINE}) error anything other than MemberExpr.left.IdentExpr needs more work')
			}
		}
		ast.BasicLitExpr {
			if p.depth_quirk_workaround() {
				return
			}
			var_type := match var_value_expr.kind {
				.integer { types.Type(types.primitive(.int)) }
				.float { types.Type(types.primitive(.f64)) }
				.bool { types.Type(types.primitive(.bool)) }
				.string, .cstring { types.Type(types.String(0)) }
				.rune { types.c_type_rune }
			}
			var := types.Var{
				ident: var_ident
				type:  var_type
			}
			scope.insert(var_ident, var) or {
				return error('(${@FILE_LINE}) error inserting "${var_ident}" (BasicLitExpr.${var_value_expr.kind}) to scope "${scope.name}": ${err.msg()}')
			}
		}
		ast.CompTimeExpr {
			if var_value_expr.ident == .if {
				// Infer `x` in `x :: $if <expr> { <stmts> } $else { <stmts> }`
				p.register_comptime_if_decl(decl_stmt, var_value_expr) or {
					return error('(${@FILE_LINE}) ${err.msg()}')
				}
			}
			if var_value_expr.ident == .run {
				inner_expr := p.ast.expr(var_value_expr.expr)
				if inner_expr is ast.CallExpr {
					callee_expr := p.ast.expr((inner_expr as ast.CallExpr).callee)
					if callee_expr is ast.IdentExpr {
						ident := (callee_expr as ast.IdentExpr).value
						type_type, _ := facts.find_type_or_error(ident, facts.key) or { return }
						fn_type := type_type as types.FnType
						if fn_rt := fn_type.return_type {
							if scope.find(var_ident) == none {
								var := types.Var{
									ident: var_ident
									type:  fn_rt
								}
								scope.insert(var_ident, var) or {
									return error('(${@FILE_LINE}) error inserting "${var_ident}" (CompTimeExpr) to scope "${scope.name}": ${err.msg()}')
								}
							}
						} else {
							return error('(${@FILE_LINE}) error function "${ident}" does not return anything and a result can not be assigned to "${var_ident}"')
						}
					}
				}
			}
		}
		ast.IdentExpr {
			ident := var_value_expr.value
			obj, obj_scope := facts.find_object(ident, facts.key)
			if obj != none {
				if obj is types.Type {
					var := types.Var{
						ident: var_ident
						type:  obj
					}
					if scope.find(var_ident) == none {
						scope.insert(var_ident, var) or {
							return error('(${@FILE_LINE}) error inserting "${var_ident}" (IdentExpr) to scope "${scope.name}": ${err.msg()}')
						}
					}
				} else if obj is types.Var {
					if scope.find(var_ident) == none {
						scope.insert(var_ident, types.Var{
							ident: var_ident
							type:  types.TRef{
								ident:    obj.ident
								scope_id: obj_scope.name
							}
						}) or {
							return error('(${@FILE_LINE}) error inserting "${var_ident}" (IdentExpr->Var) to scope "${scope.name}": ${err.msg()}')
						}
					}
				}
			}
		}
		ast.PrefixExpr {
			if var_value_expr.operator.kind == .amp {
				right_expr := p.ast.expr(var_value_expr.right)
				if right_expr is ast.UnionOrStructInitExpr {
					// &Type{...} - register as Pointer{TRef{scope, TypeIdent}}
					struct_ident := right_expr.type_ident
					type_type, scope_def := facts.find_type_or_error(struct_ident, facts.key) or {
						return error('(${@FILE_LINE}) could not resolve type "${struct_ident}" for &${struct_ident}{}: ${err.msg()}')
					}
					if (type_type is types.Struct || type_type is types.Union)
						&& scope.find(var_ident) == none {
						scope.insert(var_ident, types.Var{
							ident: var_ident
							type:  types.Pointer{
								type: types.TRef{
									scope_id: scope_def.name
									ident:    struct_ident
								}
							}
						}) or {
							return error('(${@FILE_LINE}) error inserting "${var_ident}" (&StructInit) to scope "${scope.name}": ${err.msg()}')
						}
					}
				}
			}
		}
		else {
			// panic('missing handling: ${var_value_expr}')
		}
	}
}

// register_comptime_if_decl infers the type of `x` in `x :: $if ... { ... } $else { ... }`.
fn (mut p Parser) register_comptime_if_decl(decl_stmt ast.DeclStmt, value_expr ast.CompTimeExpr) ! {
	if_expr := p.ast.expr(value_expr.expr)
	if if_expr !is ast.IfExpr {
		return
	}
	ie := if_expr as ast.IfExpr
	mut ref_type := infer_branch_result_type(p.facts, p.ast, p.facts.key, ie.body) or {
		types.c_type_unknown
	}
	if ref_type.is_unknown() {
		for ei in ie.elseif {
			if t := infer_branch_result_type(p.facts, p.ast, p.facts.key, ei.body) {
				ref_type = t
				break
			}
		}
	}
	if ref_type.is_unknown() && ie.else != ast.c_nothing {
		if t := infer_branch_result_type(p.facts, p.ast, p.facts.key, ie.else) {
			ref_type = t
		}
	}
	if ref_type.is_unknown() {
		return
	}
	mut scope := p.facts.scope(p.facts.key)
	if scope.find(decl_stmt.ident) != none {
		return
	}
	if ref_type is types.FnType {
		scope.insert(decl_stmt.ident, types.Type(ref_type)) or {
			return error('error inserting "${decl_stmt.ident}" (`\$if` expression FnType) to scope "${scope.name}": ${err.msg()}')
		}
	} else {
		scope.insert(decl_stmt.ident, types.Var{
			ident: decl_stmt.ident
			type:  ref_type.default_type()
		}) or {
			return error('error inserting "${decl_stmt.ident}" (`\$if` expression Var) to scope "${scope.name}": ${err.msg()}')
		}
	}
}

// infer_branch_result_type infers (or `none`) the type produced by a `$if` expression branch.
pub fn infer_branch_result_type(facts &Facts, code_ast &ast.AST, key ScopeKey, branch_stmt_id ast.StmtId) ?types.Type {
	if branch_stmt_id == ast.c_nothing {
		return none
	}
	branch_stmt := code_ast.stmt(branch_stmt_id)
	if branch_stmt !is ast.BlockStmt {
		return none
	}
	block := branch_stmt as ast.BlockStmt
	if block.body.len == 0 {
		return none
	}
	last := code_ast.stmt(block.body.last())
	match last {
		ast.ExprStmt {
			return infer_type_from_expr(facts, code_ast, key, code_ast.expr(last.expr)) or {
				return none
			}
		}
		ast.DeclStmt {
			value := code_ast.expr(last.value)
			if value is ast.FnExpr {
				return types.Type(value.type())
			}
		}
		ast.CompTimeStmt {
			if last.ident != .if {
				return none
			}
			inner_stmt := code_ast.stmt(last.stmt)
			if inner_stmt !is ast.ExprStmt {
				return none
			}
			inner_expr := code_ast.expr((inner_stmt as ast.ExprStmt).expr)
			if inner_expr !is ast.IfExpr {
				return none
			}
			ie := inner_expr as ast.IfExpr
			if t := infer_branch_result_type(facts, code_ast, key, ie.body) {
				return t
			}
			for ei in ie.elseif {
				if t := infer_branch_result_type(facts, code_ast, key, ei.body) {
					return t
				}
			}
			if ie.else != ast.c_nothing {
				if t := infer_branch_result_type(facts, code_ast, key, ie.else) {
					return t
				}
			}
		}
		else {}
	}
	return none
}
