module parser

import w
import w.ast
import w.token

pub fn make(config Config) Parser {
	p := Parser{
		tokens: config.tokens
	}
	return p
}

pub struct Config {
pub:
	tokens []token.Token
}

pub struct Parser {
mut:
	index  int = -1
	tokens []token.Token
	errors []w.Error
	// Lookups
	bp_lu   map[token.Kind]BindingPower
	nud_lu  map[token.Kind]NudFunc
	led_lu  map[token.Kind]LedFunc
	stmt_lu map[token.Kind]StmtFunc
}

pub fn (mut p Parser) init() {
	p.create_token_lookups()
}

pub fn (p &Parser) done() bool {
	// return p.index >= p.tokens.len
	if cur := p.cur() {
		return cur.kind == .eof
	}
	return true
}

// next forwards the parser by 1 token and returns current token.
pub fn (mut p Parser) next() ?token.Token {
	p.index++
	for {
		if cur := p.cur() {
			// dump(cur)
			if cur.kind in [.whitespace, .nl] {
				p.index++
				continue
			}
			return cur
		}
		break
	}
	return none
}

// cur returns the token currently parsed.
pub fn (p &Parser) cur() ?token.Token {
	return p.tokens[p.index] or { none }
}

// // match returns `true` if `ch_in` matches `ch_expect`, `false` otherwise.
// // if `true` is returned the scanner also forwards to the next character.
// pub fn (mut p Parser) match(ch ?u8, ch_expect u8) bool {
// 	if is_char(ch, ch_expect) {
// 		s.next()
// 		return true
// 	}
// 	return false
// }
//
pub fn (p &Parser) peek(n u8) ?token.Token {
	return p.tokens[p.index + n] or { none }
}

pub fn (mut p Parser) parse_all() !ast.Stmt {
	mut root := ast.BlockStmt{}

	p.next()
	// dump(p.done())
	// dump(p.cur())
	for !p.done() {
		root.body << p.stmt()
	}

	return root
}

pub fn (mut p Parser) stmt() ast.Stmt {
	if tok := p.cur() {
		stmt_fn := p.stmt_lu[tok.kind] or {
			expr := parse_expr(mut p, .default)
			return ast.ExprStmt{
				expr: expr
			}
		}
		return stmt_fn(mut p)
	}
	return ast.Stmt{}
}

// pub fn (mut p Parser) expression_stmt() ast.ExprStmt{
// 	expression := parse_expr(p, .default)
// 	p.expect(.semi_colon)
//
// 	return ast.ExpressionStmt{
// 		Expression: expression,
// 	}
// }
