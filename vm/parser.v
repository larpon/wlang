module vm

import w
// import w.util
import w.token
import w.scanner

// pub const min_i8 = i8(-128)
// pub const max_i8 = i8(127)
//
// pub const min_i16 = i16(-32768)
// pub const max_i16 = i16(32767)
//
// pub const min_i32 = i32(-2147483648)
// pub const max_i32 = i32(2147483647)
//
// pub const min_int = int(-2147483648)
// pub const max_int = int(2147483647)

// -9223372036854775808 is wrong, because C compilers parse literal values
// without sign first, and 9223372036854775808 overflows i64, hence the
// consecutive subtraction by 1
// pub const min_i64 = i64(-9223372036854775807 - 1)
// pub const max_i64 = i64(9223372036854775807)
//
// pub const min_u8 = u8(0)
// pub const max_u8 = u8(255)
//
// pub const min_u16 = u16(0)
pub const max_u16 = u16(65535)

// pub const min_u32 = u32(0)
// pub const max_u32 = u32(4294967295)
//
// pub const min_u64 = u64(0)
// pub const max_u64 = u64(18446744073709551615)

@[noinit]
pub struct Parser {
pub:
	config Config
mut:
	scan   scanner.Scanner
	// chunk  Chunk
	index  int = -1
	source []u8
	// tokens []token.Token
	cur    token.Token
	prev   token.Token
	ignore []token.Kind = [.whitespace, .nl, .comment, .semi_colon]

	queue []token.Token // TODO: should be optimized, only used for peeking

pub mut:
	errors []w.WError
	// TODO: figure access pattern of this global
	// current &Compiler = unsafe { nil }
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


