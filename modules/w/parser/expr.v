module parser

// import w
import w.ast
// import w.token
import strconv

pub fn primary_expr(mut p Parser) ast.Expr {
	defer { p.next() }
	tok := p.cur()
	match tok.kind {
		.number {
			return ast.NumberExpr{
				value: strconv.atof64(tok.lexeme) or { panic(err) }
			}
		}
		.string {
			return ast.StringExpr{
				value: tok.lexeme.trim('\'"`')
			}
		}
		.ident {
			return ast.StringExpr{
				value: tok.lexeme.trim('\'"`')
			}
		}
		else {}
	}
	return ast.Expr{}
}

pub fn binary_expr(mut p Parser, left ast.Expr, bp BindingPower) ast.Expr {
	tok_operator := p.cur()
	// dump(operator_token)
	p.next()
	right := any_expr(mut p, bp)
	return ast.BinaryExpr{
		left:     left
		operator: tok_operator
		right:    right
	}
}

pub fn (mut p Parser) expr(bp BindingPower) ast.Expr {
	return any_expr(mut p, bp)
}

pub fn any_expr(mut p Parser, bp BindingPower) ast.Expr {
	mut tok := p.cur()
	nud_fn := p.nud_lu[tok.kind] or {
		p.error('${@FILE_LINE}: no (NUD) lookup for Kind.${tok.kind} (${tok.lexeme})',
			tok.pos)
		p.next() // continue after error
		return ast.ErrorExpr{
			value: p.last_error()
		}
	}

	mut left := nud_fn(mut p)
	tok = p.cur()
	for int(p.bp_lu[tok.kind]) > int(bp) {
		tok = p.cur()
		led_fn := p.led_lu[tok.kind] or {
			eprintln('${@FILE_LINE}: no (LED) lookup for Kind.${tok.kind}')
			return left
		}

		left = led_fn(mut p, left, bp)
	}

	return left
}

pub fn grouping_expr(mut p Parser) ast.Expr {
	p.expect(.lpar)
	expr := p.expr(.default)
	p.expect(.rpar)
	return expr
}
