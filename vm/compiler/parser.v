module compiler

import w
import w.util
import w.vm.chunk { Chunk, OpCode }
import w.vm.value as _ { Value }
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
	chunk  Chunk
	index  int = -1
	source []u8
	// tokens []token.Token
	cur    token.Token
	prev   token.Token
	ignore []token.Kind = [.whitespace, .nl, .comment, .semi_colon]

	queue []token.Token // TODO: should be optimized, only used for peeking

	innermost_loop_start       int = -1
	innermost_loop_scope_depth int // = 0
	innermost_loop_end         int = -1
pub mut:
	errors []w.WError
	// TODO: figure access pattern of this global
	current &Compiler = unsafe { nil }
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
	}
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

pub fn (mut p Parser) emit_jump(op_code OpCode) int {
	assert op_code in [OpCode.jump, .jump_if_false, .code_end]
	p.emit_op(op_code)
	p.emit_byte(0xff) // 16bit bytes for jumping over 65535 bytes of code
	p.emit_byte(0xff)
	// currentChunk()->count - 2
	return p.chunk.code.len - 2
}

pub fn (mut p Parser) emit_loop(loop_start int) {
	p.emit_op(.loop)

	offset := p.chunk.code.len - loop_start + 2
	if offset > max_u16 {
		p.error('loop body too large. Max is ${max_u16}')
	}

	p.emit_byte(u8((offset >> 8) & 0xff))
	p.emit_byte(u8(offset & 0xff))
}

pub fn (mut p Parser) patch_jump(offset int) {
	// -2 to adjust for the bytecode for the jump offset itself.
	// currentChunk()->count - offset - 2;
	jump := p.chunk.code.len - offset - 2

	if jump > max_u16 {
		p.error('can not jump over ${jump} bytes of code. Max is ${max_u16}')
	}

	// currentChunk()->code[offset] = (jump >> 8) & 0xff;
	// currentChunk()->code[offset + 1] = jump & 0xff;
	p.chunk.code[offset] = u8((jump >> 8) & 0xff)
	p.chunk.code[offset + 1] = u8(jump & 0xff)
}

pub fn (mut p Parser) emit_op(op_code OpCode) {
	p.chunk.write_op(op_code, pos: p.cur.pos())
}

pub fn (mut p Parser) emit_byte(b u8) {
	p.chunk.write(b, pos: p.cur.pos())
}

pub fn (mut p Parser) emit_op_byte(op_code OpCode, b2 u8) {
	// "emit_bytes"
	p.chunk.write_op(op_code, pos: p.cur.pos())
	p.chunk.write(b2, pos: p.cur.pos())
}

pub fn (mut p Parser) emit_constant(value Value) int {
	return p.chunk.write_constant(value, pos: p.cur.pos())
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
