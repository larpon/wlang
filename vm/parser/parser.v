module parser

import w
import w.util
import w.vm.chunk { Chunk, OpCode }
import w.vm.value as _ { Value }
import w.token
import w.scanner

pub fn make(config Config) Parser {
	p := Parser{
		config: config
	}
	return p
}

@[params]
pub struct Config {
pub:
	file   string
	source string
	dump   bool
}

@[noinit]
pub struct Parser {
pub:
	config Config
mut:
	scan   scanner.Scanner
	chunk  Chunk
	index  int = -1
	source []u8
	// tokens []token.Token
	cur    token.Token
	prev   token.Token
	ignore []token.Kind = [.whitespace, .nl, .comment, .semi_colon]
pub mut:
	errors []w.WError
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

pub type ParseFn = fn (mut Parser, bool)

pub struct Rule {
	prefix     ParseFn = dummy
	infix      ParseFn = dummy
	precedence Precedence
}

fn dummy(mut p Parser, can_assign bool) {}

pub fn (mut p Parser) parse() !Chunk {
	p.chunk.init()
	p.scan = scanner.make(source: p.config.source, file: p.config.file)
	p.source = p.scan.buffer

	// mut prev_tok := token.make(.unknown, '', s.pos())
	// mut tok := token.make(.unknown, '', s.pos())
	p.cur = token.make(.unknown, '', p.scan.pos())
	p.prev = token.make(.unknown, '', p.scan.pos())

	p.next()
	for !p.scan.done() {
		p.decl()

		// // p.cur = p.scan.scan()
		// kind := p.cur.kind
		// if kind in p.ignore {
		// 	continue
		// }
		// // p.tokens << tok
		//
		// match kind {
		// 	.eof {
		// 		break
		// 	}
		// 	.number, .dash, .not, .lpar, .plus, .star, .slash, .key_true, .key_false, .string {
		// 		p.expr()
		// 	}
		// 	else {
		// 		panic('TODO: token.Kind "${kind}" not implemented')
		// 	}
		// }
	}
	// if token.kind == .error {} ??? or:
	if p.scan.errors.len > 0 {
		for e in p.scan.errors {
			p.errors << e
		}
	}
	// END Parser
	p.emit_op(.return)
	return p.chunk
}

pub fn (p &Parser) last_error() w.WError {
	return p.errors[p.errors.len - 1]
}

pub fn (p &Parser) done() bool {
	// return p.index >= p.tokens.len
	// return p.cur().kind == .eof
	return p.cur.kind == .eof
}

pub fn (mut p Parser) emit_op(op_code OpCode) {
	p.chunk.write_op(op_code, p.cur.pos().line)
}

pub fn (mut p Parser) emit_op_byte(op_code OpCode, b2 u8) {
	// "emit_bytes"
	p.chunk.write_op(op_code, p.cur.pos().line)
	p.chunk.write(b2, p.cur.pos().line)
}

pub fn (mut p Parser) emit_constant(value Value) int {
	return p.chunk.write_constant(value, p.cur.pos().line)
}

// // cur returns the token currently parsed.
// pub fn (p &Parser) cur() token.Token {
// 	return p.tokens[p.index] or { token.eof() }
// }

// next forwards the parser by 1 token and returns current token.
pub fn (mut p Parser) next() token.Token {
	p.prev = p.cur
	for {
		p.cur = p.scan.scan()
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

// pub fn (p &Parser) peek(n i8) token.Token {
//   mut i := p.scan.index() + n
// 	for {
// 		peek := p.scan.peek(n)
// 		if peek.kind in p.ignore {
// 			if n > 0 {
// 				i++
// 			} else {
// 				i--
// 			}
// 			continue
// 		}
// 		return peek
// 	}
// 	return token.eof()
// }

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

pub fn (mut p Parser) error_stmt(msg string, error_config ErrorConfig) {
	p.error(msg, error_config)
	// return ast.ErrorStmt{
	// 	pos:   error_config.pos
	// 	value: p.last_error()
	// }
}

pub fn (mut p Parser) error_expr(msg string, error_config ErrorConfig) {
	p.error(msg, error_config)
	// return ast.ErrorExpr{
	// 	pos:   error_config.pos
	// 	value: p.last_error()
	// }
}

// pub fn (mut p Parser) error_type(msg string, error_config ErrorConfig) ast.ErrorType {
// 	p.error(msg, error_config)
// 	return ast.ErrorType{
// 		// pos:   error_config.pos
// 		value: p.last_error()
// 	}
// }

pub fn (mut p Parser) error(msg string, error_config ErrorConfig) {
	details := error_config.details
	mut text := msg
	if p.source.len > 0 {
		// TODO: yuk-sauce but good enough for now
		source := p.source
		pos := error_config.pos
		// NOTE: pos.index == start of token
		mut index_of_eol_above := util.index(source, `\n`, pos.index, -1) + 1
		if index_of_eol_above < 0 {
			index_of_eol_above = 0
		}
		mut index_of_start_above := util.index(source, `\n`, index_of_eol_above, -1) - 1
		excerpt_before := source#[index_of_start_above..index_of_eol_above].clone()

		mut index_of_eol := util.index(source, `\n`, pos.index, 1)
		if index_of_eol < 0 {
			index_of_eol = source.len
		}
		excerpt_mid := source#[index_of_eol_above..index_of_eol].clone()

		mut index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
		excerpt_after := source#[index_of_eol..index_of_eol_below].clone()
		mut excerpt := ''

		if excerpt_before.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_before.data) }
		}
		if excerpt_mid.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_mid.data) }
			excerpt_underline := ' '.repeat(pos.index - index_of_eol_above) + '~'.repeat(pos.len)
			excerpt += '\n' + excerpt_underline
		}
		if excerpt_after.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_after.data) }
		}
		text += '\n' + excerpt
	}

	p.errors << w.WError{
		text:     text
		location: w.Location{
			path: if p.config.file != '' { p.config.file } else { 'memory.w' }
			pos:  error_config.pos
		}
		details:  details
	}

	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
	// p.next() // advance just one token after error for now...
}
