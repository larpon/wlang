module vm

import w
// import w.util
import w.token
import w.scanner

@[noinit]
pub struct Parser {
pub:
	config Config
mut:
	scan  scanner.Scanner
	index int = -1
	// buffer []u8
	cur    token.Token
	prev   token.Token
	ignore []token.Kind = [.whitespace, .nl, .comment, .semi_colon]

	queue []token.Token // TODO: should be optimized, only used for peeking
pub mut:
	errors []w.WError
}

pub fn (mut p Parser) init() {
	// TODO: move to Parser.init() ???
	p.scan = scanner.make(source: p.config.source, file: p.config.file)
	// p.buffer = p.scan.buffer

	p.cur = token.make(.unknown, '', p.scan.pos())
	p.prev = token.make(.unknown, '', p.scan.pos())
}

@[params]
pub struct ErrorConfig {
	pos     w.Pos
	details w.Details
}

pub enum Precedence as u8 {
	none
	assignment // =
	or         // or
	and        // and
	equality   // == !=
	comparison // < > <= >=
	term       // + -
	factor     // * /
	unary      // ! -
	call       // . ()
	primary
}

pub fn (p &Parser) last_error() w.WError {
	return p.errors[p.errors.len - 1]
}

pub fn (p &Parser) done() bool {
	// return p.index >= p.tokens.len
	// return p.cur().kind == .eof
	return p.cur.kind == .eof
}

// // cur returns the token currently parsed.
// pub fn (p &Parser) cur() token.Token {
// 	return p.tokens[p.index] or { token.eof() }
// }

// next forwards the parser by 1 token and returns current token.
pub fn (mut p Parser) next() token.Token {
	p.prev = p.cur
	for {
		if p.queue.len > 0 {
			p.cur = p.queue.pop_left()
		} else {
			p.cur = p.scan.scan()
		}
		if p.config.dump {
			dump(p.cur.flat())
			// println(tok.flat())
		}
		if p.cur.kind in p.ignore {
			continue
		}
		return p.cur
	}
	return token.eof()
}

pub fn (mut p Parser) peek() token.Token {
	// if p.queue.len > n {
	// 	for tok in p.queue.reverse() {
	// 		peeked++
	// 		if p.config.dump {
	// 			dump(tok.flat())
	// 			// println(tok.flat())
	// 		}
	// 		if tok.kind in p.ignore {
	// 			continue
	// 		}
	// 		return tok
	// 	}
	// }
	//
	// assert p.queue.len == 0 // For now??!
	for {
		tok := p.scan.scan()
		p.queue << tok
		if p.config.dump {
			dump(tok.flat())
			// println(tok.flat())
		}
		if tok.kind in p.ignore {
			continue
		}
		return tok
	}
	return token.eof()
}

// expect advances to the next token if the current token matches `expect`
// the next token is returned.
pub fn (mut p Parser) expect(expected token.Kind) !token.Token {
	if expected == p.cur.kind {
		return p.next()
	}
	return error('(${@FILE_LINE}) expected ".${expected}" got ".${p.cur.kind}"')
}

pub fn (mut p Parser) expect_any(expects ...token.Kind) !token.Token {
	for expect in expects {
		if expect == p.cur.kind {
			return p.next()
		}
	}
	return error('(${@FILE_LINE}) expected any of ${expects} got ".${p.cur.kind}"')
}

// match advances to the next token if the current token matches `expect`
// the next token is returned.
pub fn (mut p Parser) match(kind token.Kind) bool {
	if p.check(kind) {
		p.next()
		return true
	}
	return false
}

pub fn (mut p Parser) check(kind token.Kind) bool {
	return kind == p.cur.kind
}
