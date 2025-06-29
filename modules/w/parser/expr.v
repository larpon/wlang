module parser

// import w
import w.ast
// import w.token
import strconv

pub fn primary_expr(mut p Parser) ast.Expr {
	defer { p.next() }
	if tok := p.cur() {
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
	}
	return ast.Expr{}
}

pub fn binary_expr(mut p Parser, left ast.Expr, bp BindingPower) ast.Expr {
	if operator_token := p.cur() {
		// dump(operator_token)
		p.next()
		right := any_expr(mut p, bp)
		return ast.BinaryExpr{
			left:     left
			operator: operator_token
			right:    right
		}
	}
	return ast.Expr{}
}

pub fn (mut p Parser) expr(bp BindingPower) ast.Expr {
	return any_expr(mut p, bp)
}

fn any_expr(mut p Parser, bp BindingPower) ast.Expr {
	if tok := p.cur() {
		nud_fn := p.nud_lu[tok.kind] or {
			panic('${@FILE_LINE}: no (NUD) lookup for Kind.${tok.kind}')
		}

		mut left := nud_fn(mut p)

		mut t := tok
		for int(p.bp_lu[t.kind]) > int(bp) {
			if tun := p.cur() {
				// if tun.kind == .eof {
				// 	return left
				// }
				t = tun
				led_fn := p.led_lu[t.kind] or {
					eprintln('${@FILE_LINE}: no (LED) lookup for Kind.${t.kind}')
					return left
					// panic('${@FILE_LINE}: no (LED) lookup for Kind.${t.kind}')
				}

				left = led_fn(mut p, left, bp)
			}
		}

		return left
	}
	panic('${@FILE_LINE}: dead end reached in any_expr')
	return ast.Expr{}
}

fn grouping_expr(mut p Parser) ast.Expr {
	p.expect(.lpar)
	expr := p.expr(.default)
	p.expect(.rpar)
	return expr
}
