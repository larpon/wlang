// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
import w.facts as _ { Scope, ScopeKey }
import w.token
import w.types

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

	mut node := ast.Expr{}
	node = if lit.index_any('.eE') >= 0 && lit[..2] !in ['0x', '0X', '0o', '0O', '0b', '0B'] {
		ast.FloatLitExpr{
			pos:   tok.pos()
			value: prefix + lit
		}
	} else {
		ast.IntegerLitExpr{
			pos:   tok.pos()
			value: prefix + lit
		}
	}
	return node
}

pub fn primary_expr(mut p Parser) ast.Expr {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	defer { p.next() }
	match tok.kind {
		.number {
			return number_expr('', tok)
		}
		.string {
			return p.string_expr()
		}
		.ident {
			return p.ident_expr()
		}
		.key_nil {
			return ast.NilExpr{
				pos: tok.pos()
			}
		}
		.key_true {
			return ast.BoolLitExpr{
				pos:   tok.pos()
				value: true
			}
		}
		.key_false {
			return ast.BoolLitExpr{
				pos:   tok.pos()
				value: false
			}
		}
		.lsbr {
			return p.array_init_expr()
		}
		.hash {
			return p.map_init_expr()
		}
		.dollar {
			return p.comp_time_expr()
		}
		else {
			return p.error_expr('(${@FILE_LINE}) no match for primary expression for Kind.${tok.kind} (${tok.lexeme}).',
				pos: tok.pos()
			)
		}
	}
}

pub fn (mut p Parser) expr(bp token.Precedence) ast.Expr {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	if p.skip() {
		return ast.error_expr('(${@FILE_LINE}) skip in ${@FN}')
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

	// $if trace_parser ? {
	// 	eprintln('>2 ${@FN} bp: ${bp} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
	// 	defer(fn) { eprintln('<2 ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	// }

	for tok.kind != .eof && int(bp) < int(tok.precedence()) {
		infix_fn := p.infix_lu[tok.kind] or { return left }
		left = infix_fn(mut p, left)
		tok = p.cur()
	}

	return left
}

pub fn (mut p Parser) grouping() ast.Expr {
	return grouping_expr(mut p)
}

// grouping_expr (Prefix/NUD) parses code like `(<expr>)`.
pub fn grouping_expr(mut p Parser) ast.Expr {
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
	// if p.match(.rpar) {
	// 	return ast.GroupExpr{
	// 		pos: start_pos
	// 		// expr: expr
	// 	}
	// }
	expr := p.expr(.lowest)
	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end in group expression: ${err.msg()}',
			pos: start_pos
		)
	}
	return ast.GroupExpr{
		pos:  start_pos
		expr: expr
	}
}

pub fn (mut p Parser) ident_expr() ast.Expr {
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

	if p.mode == .normal {
		if p.state.depth == 0 {
			var_obj, _ := p.facts.find_var(ident, p.facts.key)
			if var_obj != none {
				var_type := var_obj.type
				if var_type !is types.Primitive {
				} else {
					fqi := p.facts.key.top_level_id()
					depqi := '${p.facts.cur_scope_id()}.${ident}'
					p.facts.solver.add_once(fqi, [depqi])
				}
			}
		} else {
			var_obj, var_scope := p.facts.find_var(ident, p.facts.key, var_refs: false)
			if var_obj != none {
				var_type := var_obj.type
				if var_type is types.TRef {
					fqi := p.facts.key.top_level_id()
					depqi := '${var_type.scope_id}.${var_type.ident}'
					p.facts.solver.add_once(fqi, [depqi])
				} else if var_type is types.Pointer {
					// Pointer types have no symbol table entry of their own.
					// If the inner type is a TRef (e.g. &SomeStruct), track the dependency on that named type.
					inner := var_type.type
					if inner is types.TRef {
						fqi := p.facts.key.top_level_id()
						depqi := '${inner.scope_id}.${inner.ident}'
						p.facts.solver.add_once(fqi, [depqi])
					}
					// For &void, &int, etc.: inner type is built-in, no dependency to track.
				} else if var_type !is types.Primitive {
					// dump(var_type)
					// dump(ident)
					_, type_scope := p.facts.find_type_or_error(var_type.ident(), p.facts.key) or {
						eprintln('TODO: (${@FILE_LINE}) could not get type of ident "${var_type.ident()}", that is a sign of incomplete type parsing: ${err.msg()}')
						unsafe {
							goto todo_goto
						}
						// BUG:
						return ast.error_expr('TODO: (${@FILE_LINE}) could not get type of ident "${var_type.ident()}", that is a sign of incomplete type parsing: ${err.msg()}')
					}
					fqi := var_scope.name
					depqi := '${type_scope.name}.${var_type.ident()}'
					p.facts.solver.add_once(fqi, [depqi])
				}
			} else {
				mut ident_type := types.Type{}
				mut type_scope := &Scope(unsafe { nil })
				ident_type, type_scope = p.facts.find_type_or_error(ident, p.facts.key) or {
					if ident !in p.facts.stats.all_imports {
						// TODO: make this a panic and run `v test .` to see what is missing
						eprintln('TODO: (${@FILE_LINE}) could not get type of ident "${ident}", that is a sign of incomplete type parsing: ${err.msg()}.')
					} else {
						eprintln('TODO: (${@FILE_LINE}) type of ident "${ident}", is a module')
					}
					unsafe {
						goto todo_goto
					}
					// BUG:
					return ast.error_expr('TODO: (${@FILE_LINE}) could not get type of ident "${ident}", that is a sign of incomplete type parsing: ${err.msg()}.
This is probably OK if it is something guarded by compile time logic like:
* if "${ident}" is a module
* if "${ident}" is not yet loaded via a "\$load \'...\'" statement')
					// }
				}
				fqi := p.facts.key.top_level_id()
				mut depqi := '${type_scope.name}.${ident_type.ident()}'
				if ident_type is types.FnType {
					depqi = '${type_scope.name}.${ident}'
					if fqi == depqi {
						// recursive function
						unsafe {
							goto todo_goto
						}
					}
				}
				p.facts.solver.add_once(fqi, [depqi])
			}
		}
	}

	todo_goto:
	if ident.starts_with_capital() {
		return p.struct_init_expr()
	}
	return ast.IdentExpr{
		pos:      tok.pos()
		value:    ident
		scope_id: p.facts.cur_scope_id()
	}
}

pub fn (mut p Parser) string_expr() ast.Expr {
	tok := p.cur()
	mut delim := ''
	if dlm := tok.lexeme[0] {
		delim = dlm.ascii_str()
	}
	return ast.StringExpr{
		pos:   tok.pos()
		delim: delim
		value: tok.lexeme.trim(delim)
		hints: .const | .compile_time_const // TODO: in current phase all string expr are const (no interpolation)
	}
}

// infix_expr parses code like `<left expr> <operator> <right expr>`. For example: `a + b`.
// An "infix expression" is also known as "binary expression" and LED/Left Denotation/led
pub fn infix_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok_operator := p.cur()
	p.next()
	right := p.expr(tok_operator.precedence())
	return ast.InfixExpr{
		pos:      tok_operator.pos()
		left:     left
		operator: tok_operator
		right:    right
	}
}

// prefix_expr parses code like `-<expr>` where `-` is the prefix.
// An "prefix expression" is also known as NUD/Null Denotation/nud
pub fn prefix_expr(mut p Parser) ast.Expr {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok_operator := p.cur()
	p.next()
	right := p.expr(.prefix)
	return ast.PrefixExpr{
		pos:      tok_operator.pos()
		operator: tok_operator
		right:    right
	}
}

// assignment_expr (Infix/LED)
pub fn assignment_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok_operator := p.cur()

	// De-sugar `<left>++` to `<left> = <left> + 1`
	if tok_operator.kind == .plus_plus {
		p.next()
		return ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.assign, '=', tok_operator.pos())
			right:    ast.InfixExpr{
				pos:      tok_operator.pos()
				left:     left
				operator: token.make(.plus, '+', tok_operator.pos())
				right:    number_expr('', token.make(.number, '1', tok_operator.pos()))
			}
		}
	} else if tok_operator.kind == .dash_dash {
		// De-sugar `<left>--` to `<left> = <left> - 1`
		p.next()
		return ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.assign, '=', tok_operator.pos())
			right:    ast.InfixExpr{
				pos:      tok_operator.pos()
				left:     left
				operator: token.make(.dash, '-', tok_operator.pos())
				right:    number_expr('', token.make(.number, '1', tok_operator.pos()))
			}
		}
	}
	p.next()
	right := p.expr(tok_operator.precedence())

	if tok_operator.kind == .plus_assign {
		// De-sugar `<left> += <right>` to `<left> = <left> + <right>`
		return ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.assign, '=', tok_operator.pos())
			right:    ast.InfixExpr{
				pos:      tok_operator.pos()
				left:     left
				operator: token.make(.plus, '+', tok_operator.pos())
				right:    right
			}
		}
	} else if tok_operator.kind == .dash_assign {
		// De-sugar `<left> -= <right>` to `<left> = <left> - <right>`
		return ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.assign, '=', tok_operator.pos())
			right:    ast.InfixExpr{
				pos:      tok_operator.pos()
				left:     left
				operator: token.make(.dash, '-', tok_operator.pos())
				right:    right
			}
		}
	}

	return ast.AssignExpr{
		pos:      tok_operator.pos()
		left:     left
		operator: tok_operator
		right:    right
	}
}

pub fn call_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	start_pos := tok.pos()

	// NOTE: no "p.expect(.lpar) or { ... }" here since the caller (primary_expr) does a p.next()...
	if tok.kind != .lpar {
		return p.error_expr('(${@FILE_LINE}) could not parse call expression.', pos: start_pos)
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

fn finish_call(mut p Parser, start_pos w.Pos, callee ast.Expr) ast.Expr {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	tok := p.cur()
	mut arguments := []ast.Expr{}

	if tok.kind != .rpar {
		for !p.done() {
			arguments << p.expr(.lowest)
			if p.match(.comma) {
				continue
			}
			break
		}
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

	if p.mode == .normal {
		// if mut expr is ast.CallExpr {
		// callee := expr.callee
		// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
		if callee is ast.MemberExpr {
			if callee.left is ast.IdentExpr {
				key := p.facts.key // ScopeKey.from_id(expr.scope_id)
				ident_left := (callee.left as ast.IdentExpr).value
				var_opt, _ := p.facts.find_var(ident_left, key)
				if var_opt != none {
					type := var_opt.type
					if type is types.Struct {
						// expr.args << callee.left
						arguments << callee.left
					}
				}
			}
		}
	}

	return ast.CallExpr{
		pos:      start_pos
		callee:   callee
		args:     arguments
		scope_id: p.facts.cur_scope_id()
	}
}

// index_expr parses code like `<left expr>[<index expr>]`
pub fn index_expr(mut p Parser, left ast.Expr) ast.Expr {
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

	mut index_expr := p.expr(.lowest)

	p.expect(.rsbr) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of index access expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	return ast.IndexExpr{
		left:  left
		index: index_expr
	}
}

// fn_expr parses code like `fn <(r Receiver)> <ident>(<parameter,>?) <{block stmt}>`
pub fn (mut p Parser) fn_expr() ast.Expr {
	return fn_expr(mut p)
}

// fn_expr parses code like `fn <(r Receiver)> <ident>(<parameter,>?) <{block stmt}>`
pub fn fn_expr(mut p Parser) ast.Expr {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	start_pos := p.cur().pos()
	p.expect(.key_fn) or {
		return p.error_expr('(${@FILE_LINE}) error parsing start of function declaration statement ${err.msg()}',
			pos: start_pos
		)
	}
	mut scope_def := p.scope()
	scope_def_id := p.facts.cur_scope_id()

	mut captures := []string{}
	mut is_method := false
	mut receiver_ident := token.make(.error, '', start_pos)
	mut receiver_type := types.Type(types.Err{
		value: w.WError{
			area: .parser
			pos:  start_pos
		}
	})
	// NOTE: done like this to solve parsing anon functions looking like this: `fn (a <type>) <type> {}`
	if p.cur().kind == .lpar && p.peek(1).kind == .ident && p.peek(2).kind == .ident
		&& p.peek(2).lexeme.starts_with_capital() {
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
		receiver_type = p.type()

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
	// Guarantees an ident for *all* functions
	ident := if p.match(.ident) {
		p.peek(-1).lexeme
	} else {
		if decl_data.ident == '' || decl_data.ident == scope_def_id.all_after_last('.') {
			p.state.anonymous++
			'anon_${p.state.anonymous}'
		} else {
			decl_data.ident
		}
	}
	decl_data.ident = ident
	p.state.decl_stack << decl_data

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

	for !p.done() && p.cur().kind != .rpar {
		param_ident := p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) no identifier found in function "${ident}" parameters declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		type := p.type()
		parameter := ast.FnParameter{
			pos:   param_ident.pos()
			ident: param_ident.lexeme
			type:  type
		}

		parameters << parameter
		if p.match(.comma) {
			continue
		}
		break
	}

	if parameters.len > w.c_max_fn_parameters {
		return p.error_expr('(${@FILE_LINE}) parameter list of "${ident}" is longer than the allowed ${w.c_max_fn_parameters}',
			pos: start_pos.extend(p.cur().pos())
		)
	}

	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of "${ident}" call expression ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	mut return_type := ?types.Type(none)
	if p.cur().kind in [.ident, .key_fn, .amp] {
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

	// open scope for this function or method
	mut scope_body := p.scope()
	// scope_body_key := p.facts.cur_scope_id()

	// Check for trailing `$foreign <ident>`.
	peek_foreign := p.peek(1)
	is_foreign := p.cur().kind == .dollar && peek_foreign.kind == .ident
		&& peek_foreign.lexeme == '${w.CompileTimeIdent.foreign}'

	if p.mode == .types && p.state.types_pass == 2 {
		// TODO: incapsulate this in a "p.register_type" method or something??
		fn_type := types.FnType{
			params:      parameters.type()
			return_type: return_type
		}
		if is_method {
			receiver := parameters[0]
			mut struct_scope := p.facts.scope(ScopeKey.from_id('${scope_def.name}.${receiver.type.ident()}'))
			struct_scope.insert(ident, types.Type(fn_type)) or { panic(err) }
			// register the receiver in the function body scope
			// dump(receiver.ident)
			// dump(receiver.type.ident())
			// dump(scope_def.name)
			var := types.Var{
				// pos: node.pos
				ident: receiver.ident
				type:  types.TRef{
					scope_id: scope_def.name
					ident:    receiver.type.ident()
				}
			}
			// dump(ident)
			scope_body.insert(receiver.ident, var) or { panic(err) }
		} else {
			obj_opt, _ := p.facts.find_object(ident, p.facts.key)
			if obj_opt == none {
				mut k := p.facts.key
				k.pop()
				mut fn_s := p.facts.scope(k)
				fn_s.insert(ident, types.Type(fn_type)) or { panic(err) }
			}
		}
	}
	// Register parameter types
	for i, parameter in parameters {
		if is_method && i == 0 {
			continue
		}
		var := types.Var{
			// pos: node.pos
			ident: parameter.ident
			type:  parameter.type
		}
		if scope_body.find(parameter.ident) == none {
			scope_body.insert(parameter.ident, var) or { panic(err) }
		}
	}

	if p.mode == .normal {
		if !is_method {
			fqi := '${scope_def.name}.${ident}'
			p.facts.solver.add_once(fqi, [])
		}
		// NOTE: for methods, the receiver is parameters[0], so the loop covers that case as well
		for parameter in parameters {
			if parameter.type !is types.Primitive {
				fqi := '${scope_def.name}.${parameter.type.ident()}'
				p.facts.solver.add_once('${fqi}.${ident}', [fqi])
			}
		}
	}

	// If `$foreign` no body `{ ... }` follows.
	if is_foreign {
		p.expect(.dollar) or {
			return p.error_expr('(${@FILE_LINE}) error parsing \$foreign declaration: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) error parsing \$foreign declaration identifier: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		lib_tok := p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) expected library identifier after \$foreign: ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		foreign_lib := lib_tok.lexeme

		// modifiy the type of the function
		if p.mode == .types && p.state.types_pass == 2 {
			_, mut fn_scope := p.facts.find_type_or_error(ident, p.facts.key) or {
				return p.error_expr('(${@FILE_LINE}) expected previously defined function type for ${ident} (\$foreign ${foreign_lib}): ${err.msg()}',
					pos: start_pos.extend(p.cur().pos())
				)
			}
			foreign_type_var, _ := p.facts.find_var_or_error(foreign_lib, p.facts.key) or {
				return p.error_expr('(${@FILE_LINE}) type of "${foreign_lib}" (should be \$foreign ${foreign_lib}) should have a known var type at this point: ${err.msg()}',
					pos: start_pos.extend(p.cur().pos())
				)
			}
			fn_type := types.FnType{
				params:       parameters.type()
				return_type:  return_type
				foreign_type: foreign_type_var.type
			}
			fn_scope.update(ident, types.Type(fn_type)) or { panic(err) }
		}

		return ast.FnExpr{
			pos:         start_pos
			ident:       ident
			scope_id:    scope_def_id
			is_method:   is_method
			captures:    captures
			params:      parameters
			body:        ast.BlockStmt{
				pos:       p.cur().pos()
				is_scoped: false
			}
			return_type: return_type
			foreign_lib: lib_tok.lexeme
		}
	}

	body := p.block_stmt(is_scoped: false)
	if body is ast.ErrorStmt {
		return ast.ErrorExpr{
			pos:   body.pos
			value: body.value
		}
	}

	// TODO: should be CAT check errors
	// w_return_type := return_type // TODO: was previously ".w()" .. needs fixing in the below logic
	// // dump(body)
	// body_block := body as ast.BlockStmt
	// if body_block.body.len > 0 {
	// 	last_stmt := body_block.body.last()
	// 	if last_stmt is ast.ReturnStmt {
	// 		// dump(last_stmt)
	// 		if _ := last_stmt.expr {
	// 			// if last_stmt_expr := last_stmt.expr {
	// 			// TODO: missing functionality for looking up the type of identifiers...
	// 			// dump(p.infer_type_from_expr(last_stmt_expr))
	// 			// w_return_expr_type := p.infer_type_from_expr(last_stmt_expr)
	// 			// if w_return_type != w_return_expr_type {
	// 			// 	return p.error_expr('(${@FILE_LINE}) function "${ident}" should return "${w_return_type}", not "${w_return_expr_type.type_name()}"',
	// 			// 		pos:     last_stmt.pos
	// 			// 		details: w.Details{
	// 			// 			text: 'Function "${ident}" has a return type of ${w_return_type.type_name()}'
	// 			// 		}
	// 			// 	)
	// 			// }
	// 		} else {
	// 			if w_return_type != .void {
	// 				fn_name := if ident != '' { '"' + ident + '" ' } else { '' }
	// 				return p.error_expr('(${@FILE_LINE}) function ${fn_name}should not return anything',
	// 					pos: last_stmt.pos
	// 				)
	// 			}
	// 		}
	// 	} else {
	// 		// TODO: disabled for now, all this is a mess. Connection with "small_rescursive_program_01" in `tests/vm_recursive_closure_fn_test.v`...
	// 		// if w_return_type != .void {
	// 		// 	fn_name := if ident != '' { '"' + ident + '" ' } else { '' }
	// 		// 	return p.error_expr('(${@FILE_LINE}) function ${fn_name}should return "${w_return_type}"',
	// 		// 		pos: last_stmt.pos
	// 		// 	)
	// 		// }
	// 	}
	// } else {
	// 	// No return statement but return type
	// 	if w_return_type != .void {
	// 		fn_name := if ident != '' { '"' + ident + '" ' } else { '' }
	// 		return p.error_expr('(${@FILE_LINE}) function ${fn_name}does not have a body so it can not return "${w_return_type}"',
	// 			pos: return_pos
	// 		)
	// 	}
	// }

	return ast.FnExpr{
		pos:         start_pos
		ident:       ident
		scope_id:    scope_def_id
		is_method:   is_method
		captures:    captures
		params:      parameters
		body:        body
		return_type: return_type
	}
}

// member_expr parses code like `<left>.<ident>`.
pub fn member_expr(mut p Parser, left ast.Expr) ast.Expr {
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
	ident := p.cur()
	p.expect(.ident) or {
		return p.error_expr('(${@FILE_LINE}) could not parse identifier of member access expression: ${err.msg()}',
			pos: ident.pos()
		)
	}

	member_expr := ast.MemberExpr{
		pos:      start_pos
		ident:    ident.lexeme
		left:     left
		scope_id: p.facts.cur_scope_id()
	}

	if p.mode == .normal {
		if left is ast.IdentExpr {
			l_ident := left.value
			r_ident := ident.lexeme

			// TODO: handle module idents
			l_var_obj, l_var_scope := p.facts.find_var_or_error(l_ident, p.facts.key) or {
				if l_ident !in p.facts.stats.all_imports {
					panic('TODO: (${@FILE_LINE}) could not get var of left ident "${l_ident}" in member expr, that is a sign of incomplete type parsing: ${err.msg()}.')
				} else {
					eprintln('TODO: (${@FILE_LINE}) type of ident "${l_ident}", is an import and should be dealt with after imports?')
				}
				return member_expr
			}
			l_type_obj, l_type_scope := p.facts.find_type_or_error(l_var_obj.type.ident(),
				p.facts.key) or {
				panic('(${@FILE_LINE}) could not get type of left ident "${l_var_obj.type.ident()}" in member expr, that is a sign of incomplete type parsing: ${err.msg()}')
			}

			if l_type_obj is types.Struct {
				fqi := l_var_scope.name
				// dump(fqi)
				dep_fqi := '${l_type_scope.name}.${l_type_obj.ident}.${r_ident}'
				// dump(dep_fqi)
				p.facts.solver.add_once(fqi, [dep_fqi])
			}
		}
	}
	return member_expr
}

// <ident>{ f1: <expr>, f2: ... }
pub fn (mut p Parser) struct_init_expr() ast.Expr {
	$if trace_parser ? {
		p.trace('>', @FN)
		defer(fn) { p.trace('<', @FN) }
	}
	if p.skip() {
		return ast.error_expr('(${@FILE_LINE}) skip ${@FN}')
	}
	mut tok := p.cur()
	start_pos := tok.pos()
	ident := tok

	p.expect(.ident) or {
		return p.error_expr('(${@FILE_LINE}) could not parse struct init expression: ${err.msg()}',
			pos: start_pos
		)
	}
	if !ident.lexeme.starts_with_capital() {
		return p.error_expr('(${@FILE_LINE}) expected an uppercase letter as struct identifier in struct init expression',
			pos: start_pos
		)
	}

	if p.mode == .normal {
		// TODO: should probably be in a CAT check step - not checked in CI/tests currently
		type_type, _ := p.facts.find_type_or_error(ident.lexeme, p.facts.key) or {
			return p.error_expr('(${@FILE_LINE}) expected struct type for "${ident.lexeme}" but no type was found: ${err.msg()}',
				pos: start_pos
			)
		}
		if type_type !is types.Struct {
			return p.error_expr('(${@FILE_LINE}) expected struct type for "${ident.lexeme}" got "${type_type.type_name()}" instead',
				pos: start_pos
			)
		}
	}

	mut fields := []ast.KeyValueExpr{}

	// {...}
	if p.match(.lcbr) {
		tok = p.cur()
		for !p.done() && tok.kind != .rcbr {
			// kv_tok_start := p.cur()
			key_expr := p.expr(.lowest)
			// if mut key_expr is ast.IdentExpr {
			// }

			p.expect(.colon) or {
				return p.error_expr('(${@FILE_LINE}) could not parse struct init field expression: ${err.msg()}',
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
			return p.error_expr('(${@FILE_LINE}) expected .rcbr ("}") but got "${p.cur().kind}" at end of struct init expression.',
				pos: start_pos.extend(p.cur().pos())
			)
		}
	}

	mut struct_init_expr := ast.StructInitExpr{
		pos:        start_pos
		type_ident: ident.lexeme
		// type_module
		fields: fields
	}

	if p.mode == .normal {
		type, scope := p.facts.find_type_or_error(ident.lexeme, p.facts.key) or {
			panic('(${@FILE_LINE}) could not get type of StructInitExpr ident "${ident.lexeme}", that is a sign of incomplete type parsing: ${err.msg()}')
		}
		type_st := type as types.Struct
		// dump(type_st)
		fqi := '${scope.name}.${ident.lexeme}'
		if decl := p.facts.struct_decls[fqi] {
			for field in type_st.fields {
				if !struct_init_expr.has_field(field.ident) {
					decl_field := decl.get_field(field.ident) or {
						panic('(${@FILE_LINE}) could not get field StructInitExpr ident "${ident.lexeme}": ${err.msg()}')
					}
					default := if default_expr := decl_field.default {
						default_expr
					} else {
						decl_field.default_value()
					}
					struct_init_expr.add_field(field.ident, fqi, default)
				}
			}
		}
	}

	return struct_init_expr
}

pub fn (mut p Parser) array_init_expr() ast.Expr {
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
		type = p.type()
		if type.is_unknown() {
			return p.error_expr('(${@FILE_LINE}) expected a known type for array',
				pos: p.cur().pos()
			)
		}
		p.expect(.lcbr) or {
			return p.error_expr('(${@FILE_LINE}) could not parse array initializer expression: ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		// TODO: rest
		p.expect(.rcbr) or {
			return p.error_expr('(${@FILE_LINE}) could not parse end of array initializer expression: ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
		return ast.ArrayInitExpr{
			pos:  start_pos
			type: type
			len:  ast.Expr(ast.IntegerLitExpr{
				pos:   start_pos
				value: '0'
			})
		}
	}

	tok = p.cur()
	mut exprs := []ast.Expr{}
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
			break
		}
	}
	// NOTE: no "p.expect(.rsbr) or { ... }" here since the caller (primary_expr) does a p.next()...
	if p.cur().kind != .rsbr {
		return p.error_expr('(${@FILE_LINE}) unexpected token "${tok.kind}" after array init expression.',
			pos: start_pos.extend(p.cur().pos())
		)
	}

	if exprs.len > 0 {
		type = p.infer_type_from_expr(exprs[0])
	}
	if type.is_unknown() {
		return p.error_expr('(${@FILE_LINE}) could not infer type for array.',
			pos: start_pos
		)
	}

	return ast.ArrayInitExpr{
		pos:   start_pos
		type:  type
		exprs: exprs
		// init  Expr
		// cap   Expr
		len: ast.Expr(ast.IntegerLitExpr{
			pos:   start_pos
			value: '${exprs.len}'
		})
	}
}

pub fn (mut p Parser) map_init_expr() ast.Expr {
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

	mut key_type := types.Type(types.Err{
		value: p.make_w_error('(${@FILE_LINE}) could not resolve key type for map',
			pos: start_pos
		)
	})
	mut value_type := types.Type(types.Err{
		value: p.make_w_error('(${@FILE_LINE}) could not resolve value type for map',
			pos: start_pos
		)
	})
	mut kv_exprs := []ast.KeyValueExpr{}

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
				if kv_exprs.len == 0 {
					key_type = p.infer_type_from_expr(key_expr)
					value_type = p.infer_type_from_expr(value_expr)
				}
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
		// TODO: initializer
		p.expect(.rcbr) or {
			return p.error_expr('(${@FILE_LINE}) could not parse end of empty map init expression: ${err.msg()}',
				pos: start_pos.extend(p.cur().pos())
			)
		}
	}

	return ast.MapInitExpr{
		pos:        start_pos
		key_type:   key_type
		value_type: value_type
		kv_exprs:   kv_exprs
		// init  Expr
		// cap   Expr
		len: ast.Expr(ast.IntegerLitExpr{
			pos:   start_pos
			value: '${kv_exprs.len}'
		})
	}
}

pub fn (mut p Parser) comp_time_expr() ast.Expr {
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

	expr := p.expr(.ltgt) // TODO: this may not work for all cases, it was adjusted for `assert $run ... == 24` in "tests/vm/compile_time_assert_run_const_in_main.w"

	// if p.prev().kind == .rpar {
	p.index-- // TODO: this is odd. If not here `primary_expr` will do `p.next()` as part of it's loop. Figure out how to do this in a nice way
	$if trace_parser ? {
		p.trace('+ TODO HACK +', @FN)
	}
	// }

	if p.mode == .normal {
		match compile_time_ident {
			.run {
				p.facts.stats.comptime.run_expr++
			}
			.system_library {
				p.facts.stats.comptime.system_library_expr++
			}
			.foreign {}
			.if, .load, .import {}
		}
		if p.state.depth > 0 {
			mut decl_data := p.state.decl_stack.pop()
			decl_data.hints.clear(.compile_time_const)
			p.state.decl_stack << decl_data
		}
	}

	return ast.CompTimeExpr{
		pos:   start_pos
		ident: compile_time_ident
		expr:  expr
	}
}
