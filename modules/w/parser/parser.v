module parser

import w
import w.ast
import w.token

pub fn make(config Config) Parser {
	p := Parser{
		config: config
		tokens: config.tokens
	}
	return p
}

pub struct Config {
pub:
	file   string
	tokens []token.Token
}

pub struct Parser {
pub:
	config Config
mut:
	index  int = -1
	tokens []token.Token
	// Lookups
	bp_lu   map[token.Kind]BindingPower
	nud_lu  map[token.Kind]NudFunc
	led_lu  map[token.Kind]LedFunc
	stmt_lu map[token.Kind]StmtFunc
pub mut:
	errors []w.WError
}

pub fn (mut p Parser) init() {
	p.create_token_lookups()
}

pub fn (mut p Parser) error(msg string, pos w.Pos) {
	p.errors << w.WError{
		text:     msg
		location: w.Location{
			path:  if p.config.file != '' { p.config.file } else { 'memory.w' }
			start: pos
			// end:   token.
		}
	}

	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
	p.next() // advance just one token after error for now...
}

pub fn (p &Parser) last_error() w.WError {
	return p.errors[p.errors.len - 1]
}

pub fn (p &Parser) done() bool {
	// return p.index >= p.tokens.len
	return p.cur().kind == .eof
}

// next forwards the parser by 1 token and returns current token.
pub fn (mut p Parser) next() token.Token {
	p.index++
	for {
		cur := p.cur()
		// dump(cur)
		if cur.kind in [.whitespace, .nl] {
			p.index++
			continue
		}
		return cur
	}
	return token.eof()
}

// cur returns the token currently parsed.
pub fn (p &Parser) cur() token.Token {
	return p.tokens[p.index]
}

// expect advance to the next token if the current token matches `expect`
// the next token is returned.
pub fn (mut p Parser) expect(expect token.Kind) token.Token {
	cur := p.cur()
	if expect == cur.kind {
		return p.next()
	}
	p.error('${@FILE_LINE}: expected .${expect} got .${cur.kind}', cur.pos)
	return token.error('${@FILE_LINE}: expected .${expect} got .${cur.kind}')
}

pub fn (p &Parser) peek(n u8) token.Token {
	return p.tokens[p.index + n] or { token.eof() }
}

pub fn (mut p Parser) parse_all() !ast.Stmt {
	mut root := ast.BlockStmt{}
	p.next() // first forward
	// dump(p.done())
	// dump(p.cur())
	for !p.done() {
		root.body << p.stmt()
	}

	return root
}

pub fn (mut p Parser) stmt() ast.Stmt {
	tok := p.cur()
	stmt_fn := p.stmt_lu[tok.kind] or {
		expr := any_expr(mut p, .default)
		return ast.ExprStmt{
			expr: expr
		}
	}
	return stmt_fn(mut p)
}

// pub fn (mut p Parser) expression_stmt() ast.ExprStmt{
// 	expression := parse_expr(p, .default)
// 	p.expect(.semi_colon)
//
// 	return ast.ExpressionStmt{
// 		Expression: expression,
// 	}
// }
