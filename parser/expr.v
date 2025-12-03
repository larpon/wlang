module parser

import w
import w.ast
// import w.facts
import w.token
import w.types

pub fn number_expr(prefix string, tok token.Token) ast.Expr {
	$if trace_parser ? {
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
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	tok := p.cur()
	defer { p.next() }
	match tok.kind {
		.number {
			return number_expr('', tok)
		}
		.string {
			mut delim := ''
			if dlm := tok.lexeme[0] {
				delim = dlm.ascii_str()
			}
			return ast.StringExpr{
				pos:   tok.pos()
				delim: delim
				value: tok.lexeme.trim(delim)
			}
		}
		.ident {
			if tok.lexeme.starts_with_capital() {
				return p.struct_init_expr()
			}
			return ast.IdentExpr{
				pos:   tok.pos()
				value: tok.lexeme
				scope: p.facts.key.str()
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
		else {
			return p.error_expr('(${@FILE_LINE}) no match for primary expression for Kind.${tok.kind} (${tok.lexeme}).',
				pos: tok.pos()
			)
		}
	}
}

pub fn (mut p Parser) expr(bp token.Precedence) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} ${p.mode} bp: ${bp} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	if p.skip() {
		return p.no_expr()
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
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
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

// infix_expr parses code like `<left expr> <operator> <right expr>`. For example: `a + b`.
// An "infix expression" is also known as "binary expression" and LED/Left Denotation/led
pub fn infix_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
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
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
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
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	tok_operator := p.cur()

	// De-sugar `i++` to `i = i + 1`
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
		// De-sugar `i--` to `i = i - 1`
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
	return ast.AssignExpr{
		pos:      tok_operator.pos()
		left:     left
		operator: tok_operator
		right:    right
	}
}

pub fn call_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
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
		eprintln('> ${@FN} ${p.mode} (${p.facts.key.str()}) prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} (${p.facts.key.str()}) prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	tok := p.cur()
	mut arguments := []ast.Expr{}

	// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
	if callee is ast.MemberExpr {
		if callee.left is ast.IdentExpr {
			key := p.facts.key // ScopeKey.from_id(expr.caller)
			ident_left := (callee.left as ast.IdentExpr).value
			obj_opt, _ := p.facts.find_object(ident_left, key) // TODO: make a find_var() ...
			if obj_opt != none {
				type := obj_opt.type()
				if type is types.Struct {
					arguments << callee.left
				}
			}
		}
	}

	if tok.kind != .rpar {
		for !p.done() {
			arguments << p.expr(.lowest)
			// TODO: limit amount of arguments!?
			if p.match(.comma) {
				continue
			}
			break
		}
	}

	// paren :=
	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of call expression: ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	ce := ast.CallExpr{
		pos:    start_pos
		callee: callee
		args:   arguments
		caller: p.facts.key.str()
	}
	// if p.mode != .types {
	// 	p.facts.call_exprs << ce
	// }
	return ce
}

// index_expr parses code like `<left expr>[<index expr>]`
pub fn index_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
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
		eprintln('> ${@FN} ${p.mode} (${p.facts.key}) prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} (${p.facts.key}) prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	start_pos := p.cur().pos()
	p.expect(.key_fn) or {
		return p.error_expr('(${@FILE_LINE}) error parsing start of function declaration statement ${err.msg()}',
			pos: start_pos
		)
	}

	mut captures := []string{}
	mut is_method := false
	mut receiver_ident := token.make(.error, '', start_pos)
	mut receiver_type := token.make(.error, '', start_pos)
	// NOTE: done like this to solve parsing anon functions looking like this: `fn (a <type>) <type> {}`
	if p.cur().kind == .lpar && p.peek(1).kind == .ident && p.peek(2).kind == .ident
		&& p.peek(2).lexeme.starts_with_capital() {
		p.expect(.lpar) or {
			return p.error_expr('(${@FILE_LINE}) error parsing receiver name of method declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}

		// receiver for method
		receiver_ident = p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) error parsing receiver name of method declaration statement ${err.msg()}',
				pos: p.cur().pos()
			)
		}
		receiver_type = p.cur()
		p.expect(.ident) or {
			return p.error_expr('(${@FILE_LINE}) error parsing receiver type of method declaration statement ${err.msg()}',
				pos: p.cur().pos()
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
				// TODO: limit amount of arguments!?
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

	ident := if p.match(.ident) {
		p.peek(-1).lexeme
	} else {
		defer(fn) { p.state.variable_ident = '' }
		p.state.variable_ident
		if p.state.variable_ident == '' {
			p.state.anonymous++
			'anon_${p.state.anonymous}'
		} else {
			p.state.variable_ident
		}
	}

	p.expect(.lpar) or {
		fn_name := if ident != '' { '"' + ident + '" ' } else { '' }
		return p.error_expr('(${@FILE_LINE}) no "(" found in function ${fn_name}declaration statement ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	mut parameters := []ast.FnParameter{}

	for !p.done() && p.cur().kind != .rpar {
		param_ident := p.cur()
		p.expect(.ident) or {
			fn_name := if ident != '' { '"' + ident + '" ' } else { '' }
			return p.error_expr('(${@FILE_LINE}) no identifier found in function ${fn_name}parameters declaration statement ${err.msg()}',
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
		// TODO: limit amount of arguments!?
		if p.match(.comma) {
			continue
		}
		break
	}

	p.expect(.rpar) or {
		fn_name := if ident != '' { '"' + ident + '" ' } else { '' }
		return p.error_expr('(${@FILE_LINE}) could not parse end of ${fn_name}call expression ${err.msg()}',
			pos: p.cur().pos()
		)
	}

	// return_pos := p.cur().pos()
	mut return_type := types.Type(types.Void(0)) // TODO: have a constant
	if p.cur().kind in [.ident, .key_fn] {
		return_type = p.type()
	}

	mut scope_def := p.scope()
	scope_def_key := p.facts.key.str()

	if is_method {
		p.facts.key.add(receiver_type.lexeme)
		defer(fn) {
			p.facts.key.pop()
		}
	}
	p.facts.key.add(ident)
	defer {
		p.facts.key.pop()
	}

	// open scope for this function or method
	mut scope_body := p.scope()
	// scope_body_key := p.facts.key.str()

	if p.mode == .types {
		// TODO: incapsulate this in a "p.register_type" method or something??
		fn_type := types.FnType{
			params:      parameters.type()
			return_type: return_type
		}
		if is_method {
			type_opt, _ := p.facts.find_type(receiver_type.lexeme, p.facts.key)
			mut obj := types.Type{}
			if type_opt != none {
				// TODO: implement a types.expect() or { error } ??
				mut st := type_opt as types.Struct
				st.methods << types.Method{
					ident: ident
					type:  fn_type
				}
				obj = types.Type(st)
				scope_def.update(receiver_type.lexeme, obj) or { panic(err) }
			} else {
				mut st := types.Struct{
					ident: receiver_type.lexeme
				}
				st.methods << types.Method{
					ident: ident
					type:  fn_type
				}
				obj = types.Type(st)
				scope_def.insert(receiver_type.lexeme, obj) or { panic(err) }
				// panic('TODO type is not complete as it should be. Complexity goes through the roof??')
			}
			// register the receiver in the function body scope
			scope_body.insert(receiver_ident.lexeme, obj) or { panic(err) }
		} else {
			obj_opt, _ := p.facts.find_object(ident, p.facts.key)
			if obj_opt == none {
				mut k := p.facts.key
				k.pop()
				mut fn_s := p.facts.scope(k)
				fn_s.insert(ident, types.Type(fn_type)) or { panic(err) }
			}
		}

		// scope_def.insert(ident, types.Type(st)) or { panic(err) }
		// p.state.variable_ident = ident.lexeme
	}

	// NOTE: for now there's always a function body
	mut wrapped_body := ?ast.Stmt(none)
	body := p.block_stmt()
	if body is ast.ErrorStmt {
		return ast.ErrorExpr{
			pos:   body.pos
			value: body.value
		}
	}

	mut receiver := ?ast.Receiver(none)
	if is_method {
		receiver = ast.Receiver{
			name:  receiver_ident.lexeme
			ident: receiver_type.lexeme
		}
	}

	// TODO: should be checker errors
	// w_return_type := return_type.w()
	// // dump(body)
	// body_block := body as ast.BlockStmt
	// if body_block.body.len > 0 {
	// 	last_stmt := body_block.body.last()
	// 	if last_stmt is ast.ReturnStmt {
	// 		// dump(last_stmt)
	// 		if _ := last_stmt.expr {
	// 			// if last_stmt_expr := last_stmt.expr {
	// 			// TODO: missing functionality for looking up the type of identifiers...
	// 			// dump(p.type_from_expr(last_stmt_expr))
	// 			// w_return_expr_type := p.type_from_expr(last_stmt_expr).w()
	// 			// if w_return_type != w_return_expr_type {
	// 			// 	return p.error_expr('(${@FILE_LINE}) function "${ident}" should return "${w_return_type}", not "${w_return_expr_type}"',
	// 			// 		pos:     last_stmt.pos
	// 			// 		details: w.Details{
	// 			// 			text: 'Function "${ident}" has a return type of ${w_return_type}'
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
	wrapped_body = body

	fe := ast.FnExpr{
		pos:         start_pos
		ident:       ident
		scope:       scope_def_key
		receiver:    receiver
		captures:    captures
		params:      parameters
		body:        wrapped_body
		return_type: return_type
	}

	return fe
}

// member_expr parses code like `<left>.<ident>`.
pub fn member_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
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

	return ast.MemberExpr{
		pos:   start_pos
		ident: ident.lexeme
		left:  left
		scope: p.facts.key.str()
	}
}

// <ident>{ f1: <expr>, f2: ... }
pub fn (mut p Parser) struct_init_expr() ast.Expr {
	mut scope := p.scope()
	$if trace_parser ? {
		eprintln('> ${@FN} ${p.mode} (${p.facts.key.str()}) prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} (${p.facts.key.str()}) prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	if p.skip() {
		return p.no_expr()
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

	//  p.types.get_ident(ident.lexeme) or {
	// 	return p.error_expr('(${@FILE_LINE}) unknown struct type "${ident.lexeme}"',
	// 		pos: start_pos
	// 	)
	// }

	mut fields := []ast.KeyValueExpr{}
	mut fields_type := []types.Field{}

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
			fields_type << types.Field{
				ident: (key_expr as ast.IdentExpr).value
				type:  p.type_from_expr(value_expr)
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
			dump(p.cur())
			return p.error_expr('(${@FILE_LINE}) expected "}" but got "${p.cur().kind}" at end of struct init expression.',
				pos: start_pos.extend(p.cur().pos())
			)
		}
	}

	if p.mode != .types {
		// NOTE: this is not done during type collection since type collection is meant for collecting top-level declared
		// types only so if we are parsing a script with no `main()` we ensure only registering the variable when complete
		// type information is available and to avoid having to update type info.
		mut type_opt, _ := p.facts.find_object(ident.lexeme, p.facts.key)
		obj := if type_opt != none {
			type_opt
		} else {
			types.Object(types.Type(types.Struct{
				ident:  ident.lexeme
				fields: fields_type
			}))
		}
		type := obj.type()

		var := types.Var{
			// pos: node.pos
			ident: p.state.variable_ident
			type:  type
		}
		scope.insert(p.state.variable_ident, var) or { panic(err) }
	}

	return ast.StructInitExpr{
		pos:        start_pos
		type_ident: ident.lexeme
		fields:     fields
	}
}

pub fn (mut p Parser) array_init_expr() ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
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
			location: w.Location{
				pos: start_pos
			}
			text:     '(${@FILE_LINE}) could not resolve type for array.'
		}
	})
	if p.match(.rsbr) {
		// []<type>{<init>}
		type = p.type()
		if type.w() == .unknown {
			return p.error_expr('(${@FILE_LINE}) expected a known type for array.',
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
		type = p.type_from_expr(exprs[0])
	}
	if type.w() == .unknown {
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
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}

	mut tok := p.cur()
	start_pos := tok.pos()
	p.expect(.hash) or {
		return p.error_expr('(${@FILE_LINE}) could not parse map init expression: ${err.msg()}',
			pos: start_pos
		)
	}
	// TODO: type for multiple types ??!
	mut key_type := types.Type(types.Err{
		value: w.WError{
			location: w.Location{
				pos: start_pos
			}
			text:     '(${@FILE_LINE}) could not resolve key type for map.'
		}
	})
	mut value_type := types.Type(types.Err{
		value: w.WError{
			location: w.Location{
				pos: start_pos
			}
			text:     '(${@FILE_LINE}) could not resolve value type for map.'
		}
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
					key_type = p.type_from_expr(key_expr)
					value_type = p.type_from_expr(value_expr)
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
			// TODO: error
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
