module parser

import w
import w.ast
import w.token

pub fn number_expr(prefix string, tok token.Token) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} prefix: "${prefix}"')
		defer { eprintln('< ${@FN} prefix: "${prefix}"') }
	}
	lit := tok.lexeme
	// dump(lit)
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
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	defer { p.next() }
	tok := p.cur()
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
			return ast.IdentExpr{
				pos:   tok.pos()
				value: tok.lexeme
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
		else {
			return p.error_expr('(${@FILE_LINE}) no match for primary expression for Kind.${tok.kind} (${tok.lexeme})',
				pos: tok.pos()
			)
		}
	}
}

// infix_expr parses code like `<left expr> <operator> <right expr>`. For example: `a + b`.
// An "infix expression" is also known as a "binary expression"
pub fn infix_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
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

pub fn (mut p Parser) expr(bp token.Precedence) ast.Expr {
	return any_expr(mut p, bp)
}

pub fn any_expr(mut p Parser, bp token.Precedence) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	mut tok := p.cur()

	prefix_fn := p.prefix_lu[tok.kind] or {
		return p.error_expr('(${@FILE_LINE}) no (Prefix/NUD) lookup for Kind.${tok.kind} (${tok.lexeme})',
			pos: tok.pos()
		)
	}

	mut left := prefix_fn(mut p)
	tok = p.cur()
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
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	start_pos := p.cur().pos()
	p.expect(.lpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse group expression ${err.msg()}',
			pos: start_pos
		)
	}
	expr := p.expr(.lowest)
	p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse group expression ${err.msg()}',
			pos: start_pos
		)
	}
	return ast.GroupExpr{
		pos:  start_pos
		expr: expr
	}
}

// prefix_expr (Prefix/NUD) parses code like `-<expr>` where `-` is the prefix.
pub fn prefix_expr(mut p Parser) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	tok_operator := p.cur()
	// dump(tok_operator)
	p.next()
	tok := p.cur()
	if tok.kind == .number {
		node := number_expr(tok_operator.lexeme, tok)
		p.next()
		return node
	}
	right := any_expr(mut p, tok_operator.precedence())
	return ast.PrefixExpr{
		pos:      tok_operator.pos()
		operator: tok_operator
		right:    right
	}
}

// assignment_expr (Infix/LED)
pub fn assignment_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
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
		p.next()
		return ast.AssignExpr{
			pos:      tok_operator.pos()
			left:     left
			operator: token.make(.assign, '=', tok_operator.pos())
			right:    ast.InfixExpr{
				pos:      tok_operator.pos()
				left:     left
				operator: token.make(.plus, '-', tok_operator.pos())
				right:    number_expr('', token.make(.number, '1', tok_operator.pos()))
			}
		}
	}
	// dump(tok_operator)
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
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	// defer { p.next() }
	tok := p.cur()
	start_pos := tok.pos()

	if tok.kind != .lpar {
		return p.error_expr('(${@FILE_LINE}) could not parse call expression', pos: start_pos)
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

pub fn finish_call(mut p Parser, start_pos w.Pos, callee ast.Expr) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	tok := p.cur()
	mut arguments := []ast.Expr{}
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

	paren := p.expect(.rpar) or {
		return p.error_expr('(${@FILE_LINE}) could not parse end of call expression ${err.msg()}',
			pos: p.cur().pos()
		)
	}
	return ast.CallExpr{
		pos:    start_pos
		callee: callee
		end:    paren.pos()
		args:   arguments
	}
}

// fn_expr parses code like `fn <ident>(<parameter,>?) <{block stmt}>`.
pub fn fn_expr(mut p Parser) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	stmt := p.fn_decl_stmt()
	if stmt is ast.FnDeclStmt {
		return stmt.to_expr()
	}
	if stmt is ast.ErrorStmt {
		return p.error_expr('(${@FILE_LINE}) expected FnDeclStmt got an error: ${stmt.value.text}',
			pos: stmt.value.location.pos
		)
	}
	return p.error_expr('(${@FILE_LINE}) could not parse fn FnDeclStmt ${stmt}', pos: stmt.pos)
}

// member_expr parses code like `<left>.<ident>`.
pub fn member_expr(mut p Parser, left ast.Expr) ast.Expr {
	$if trace_parser ? {
		eprintln('> ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer { eprintln('< ${@FN} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	// defer { p.next() }
	tok := p.cur()
	start_pos := tok.pos()

	// dump(left)
	// dump(tok)
	p.expect(.dot) or {
		return p.error_expr('(${@FILE_LINE}) could not parse member access expression ${err.msg()}',
			pos: start_pos
		)
	}
	ident := p.cur()
	p.expect(.ident) or {
		return p.error_expr('(${@FILE_LINE}) could not parse identifier of member access expression ${err.msg()}',
			pos: ident.pos()
		)
	}

	return ast.MemberExpr{
		ident: ident.lexeme
		left:  left
	}
}
