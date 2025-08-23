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

pub type ParseFn = fn (mut Parser)

pub struct Rule {
	prefix     ParseFn = dummy
	infix      ParseFn = dummy
	precedence Precedence
}

fn dummy(mut p Parser) {}

pub fn (mut p Parser) parse() !Chunk {
	p.chunk.init()
	p.scan = scanner.make(source: p.config.source, file: p.config.file)
	p.source = p.scan.buffer

	// mut prev_tok := token.make(.unknown, '', s.pos())
	// mut tok := token.make(.unknown, '', s.pos())
	p.cur = token.make(.unknown, '', p.scan.pos())
	p.prev = token.make(.unknown, '', p.scan.pos())
	for !p.scan.done() {
		p.next()
		// p.cur = p.scan.scan()
		kind := p.cur.kind
		if kind in p.ignore {
			continue
		}
		// p.tokens << tok

		match kind {
			.eof {
				break
			}
			.number, .dash, .not, .lpar, .plus, .star, .slash, .key_true, .key_false {
				p.expr()
			}
			else {
				panic('TODO: token.Kind "${kind}" not implemented')
			}
		}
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

pub fn (mut p Parser) emit_constant(value Value) {
	p.chunk.write_constant(value, p.cur.pos().line)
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
// 	mut i := p.index + n
// 	for {
// 		peek := p.tokens[i] or { token.eof() }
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
	if kind == p.cur.kind {
		p.next()
		return true
	}
	return false
}

pub fn number(mut p Parser) {
	// lit := p.cur.lexeme
	lit := p.prev.lexeme
	// dump(lit)
	if lit.index_any('.eE') >= 0 && lit[..2] !in ['0x', '0X', '0o', '0O', '0b', '0B'] {
		// ast.FloatLitExpr
		//	value: prefix + lit
		p.emit_constant(lit.f64())
	} else {
		// ast.IntegerLitExpr
		//	value: prefix + lit
		p.emit_constant(lit.int())
	}
}

pub fn (mut p Parser) expr() {
	p.precedence(.assignment)
}

pub fn binary(mut p Parser) {
	prev := p.prev
	operator_kind := prev.kind
	rule := p.get_rule(operator_kind)
	p.precedence(Precedence.from(u8(rule.precedence) + 1) or { Precedence.none })

	match operator_kind {
		.plus {
			p.emit_op(.add)
			// TODO: some common operations like "+1" and "-1" could (should?) be optimized down to only 1 op...
		}
		.dash {
			p.emit_op(.subtract)
		}
		.star {
			p.emit_op(.multiply)
		}
		.slash {
			p.emit_op(.divide)
		}
		.eq {
			p.emit_op(.eq)
		}
		.ne {
			p.emit_op(.eq)
			p.emit_op(.not)
		}
		.lt {
			p.emit_op(.lt)
		}
		.le {
			// TODO: can be optimized by having only 1 op for this
			p.emit_op(.gt)
			p.emit_op(.not)
		}
		.gt {
			p.emit_op(.gt)
		}
		.ge {
			// TODO: can be optimized by having only 1 op for this
			p.emit_op(.lt)
			p.emit_op(.not)
		}
		else {
			p.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn grouping(mut p Parser) {
	// p.expect(.lpar) or { p.error(err.msg(), pos: p.cur.pos()) }
	p.expr()
	p.expect(.rpar) or { p.error(err.msg(), pos: p.cur.pos()) }
}

pub fn unary(mut p Parser) {
	// p.expect_any(.dash, .not) or { p.error(err.msg(), pos: p.cur.pos()) }
	prev := p.prev
	p.precedence(.unary)
	match prev.kind {
		.not {
			p.emit_op(.not)
		}
		.dash {
			p.emit_op(.negate)
		}
		else {
			p.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn literal(mut p Parser) {
	prev := p.prev
	match prev.kind {
		.key_true {
			p.emit_op(.true)
		}
		.key_false {
			p.emit_op(.false)
		}
		else {
			p.error('(${@FILE_LINE}) reached unexpected code path', pos: prev.pos())
		}
	}
}

pub fn (mut p Parser) precedence(precedence Precedence) {
	p.next()
	prefix_fn := p.get_rule(p.prev.kind).prefix
	if prefix_fn == dummy {
		p.error('Expected expression')
		return
	}

	prefix_fn(mut p)

	for u8(precedence) <= u8(p.get_rule(p.cur.kind).precedence) {
		p.next()
		infix_fn := p.get_rule(p.prev.kind).infix
		infix_fn(mut p)
	}
}

pub fn (mut p Parser) get_rule(kind token.Kind) Rule {
	return match kind {
		.lpar {
			Rule{
				prefix: grouping
			}
		}
		.dash {
			Rule{
				prefix:     unary
				infix:      binary
				precedence: .term
			}
		}
		.plus {
			Rule{
				infix:      binary
				precedence: .term
			}
		}
		.slash, .star {
			Rule{
				infix:      binary
				precedence: .factor
			}
		}
		.not {
			Rule{
				prefix: unary
			}
		}
		.ne, .eq {
			Rule{
				infix:      binary
				precedence: .equality
			}
		}
		.gt, .ge, .lt, .le {
			Rule{
				infix:      binary
				precedence: .comparison
			}
		}
		.number {
			Rule{
				prefix: number
			}
		}
		.key_true, .key_false {
			Rule{
				prefix: literal
			}
		}
		else {
			Rule{}
		}
	}
}

/*
Rule rules[] = {
  //  token                prefix    infix   precedence
  // ---------------------------------------------------------
  [TOKEN_LEFT_PAREN]    = {grouping, NULL,   PREC_NONE},
  [TOKEN_RIGHT_PAREN]   = {NULL,     NULL,   PREC_NONE},
  [TOKEN_LEFT_BRACE]    = {NULL,     NULL,   PREC_NONE},
  [TOKEN_RIGHT_BRACE]   = {NULL,     NULL,   PREC_NONE},
  [TOKEN_COMMA]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_DOT]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_MINUS]         = {unary,    binary, PREC_TERM},
  [TOKEN_PLUS]          = {NULL,     binary, PREC_TERM},
  [TOKEN_SEMICOLON]     = {NULL,     NULL,   PREC_NONE},
  [TOKEN_SLASH]         = {NULL,     binary, PREC_FACTOR},
  [TOKEN_STAR]          = {NULL,     binary, PREC_FACTOR},
[TOKEN_BANG]          = {unary,    NULL,   PREC_NONE}, // ADDED
[TOKEN_BANG_EQUAL]    = {NULL,     binary, PREC_EQUALITY}, // ADDED
  [TOKEN_EQUAL]         = {NULL,     NULL,   PREC_NONE},
[TOKEN_EQUAL_EQUAL]   = {NULL,     binary, PREC_EQUALITY}, // ADDED
[TOKEN_GREATER]       = {NULL,     binary, PREC_COMPARISON}, // ADDED
[TOKEN_GREATER_EQUAL] = {NULL,     binary, PREC_COMPARISON}, // ADDED
[TOKEN_LESS]          = {NULL,     binary, PREC_COMPARISON}, // ADDED
[TOKEN_LESS_EQUAL]    = {NULL,     binary, PREC_COMPARISON}, // ADDED
  [TOKEN_IDENTIFIER]    = {NULL,     NULL,   PREC_NONE},
  [TOKEN_STRING]        = {NULL,     NULL,   PREC_NONE},
  [TOKEN_NUMBER]        = {number,   NULL,   PREC_NONE},
  [TOKEN_AND]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_CLASS]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_ELSE]          = {NULL,     NULL,   PREC_NONE},
[TOKEN_FALSE]         = {literal,  NULL,   PREC_NONE}, // ADDED
  [TOKEN_FOR]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_FUN]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_IF]            = {NULL,     NULL,   PREC_NONE},
  [TOKEN_NIL]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_OR]            = {NULL,     NULL,   PREC_NONE},
  [TOKEN_PRINT]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_RETURN]        = {NULL,     NULL,   PREC_NONE},
  [TOKEN_SUPER]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_THIS]          = {NULL,     NULL,   PREC_NONE},
[TOKEN_TRUE]          = {literal,  NULL,   PREC_NONE}, // ADDED
  [TOKEN_VAR]           = {NULL,     NULL,   PREC_NONE},
  [TOKEN_WHILE]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_ERROR]         = {NULL,     NULL,   PREC_NONE},
  [TOKEN_EOF]           = {NULL,     NULL,   PREC_NONE},
}
*/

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
