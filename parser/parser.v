module parser

import w
import w.ast
import w.util
import w.token

pub fn make(config Config) Parser {
	p := Parser{
		config: config
		tokens: config.tokens
	}
	return p
}

@[params]
pub struct Config {
pub:
	file   string
	source []u8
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
	//
	type_bp_lu  map[token.Kind]BindingPower
	type_nud_lu map[token.Kind]TypeNudFunc
	type_led_lu map[token.Kind]TypeLedFunc
pub mut:
	errors []w.WError
}

pub fn (mut p Parser) init() {
	p.register_token_lookups()
	p.register_type_lookups()
}

@[params]
pub struct ErrorConfig {
	pos     w.Pos
	details w.Details
}

pub fn (mut p Parser) error_stmt(msg string, error_config ErrorConfig) ast.ErrorStmt {
	p.error(msg, error_config)
	return ast.ErrorStmt{
		pos:   error_config.pos
		value: p.last_error()
	}
}

pub fn (mut p Parser) error_expr(msg string, error_config ErrorConfig) ast.ErrorExpr {
	p.error(msg, error_config)
	return ast.ErrorExpr{
		pos:   error_config.pos
		value: p.last_error()
	}
}

pub fn (mut p Parser) error_type(msg string, error_config ErrorConfig) ast.ErrorType {
	p.error(msg, error_config)
	return ast.ErrorType{
		// pos:   error_config.pos
		value: p.last_error()
	}
}

pub fn (mut p Parser) error(msg string, error_config ErrorConfig) {
	details := error_config.details
	mut text := msg
	if p.config.source.len > 0 {
		// TODO: yuk-sauce but good enough for now
		source := p.config.source
		pos := error_config.pos
		// NOTE: pos.index == start of token
		mut index_of_eol_above := util.index(source, `\n`, pos.index, -1)
		if index_of_eol_above < 0 {
			index_of_eol_above = 0
		}
		mut index_of_start_above := util.index(source, `\n`, index_of_eol_above, -1) - 1
		excerpt_before := source#[index_of_start_above..index_of_eol_above].clone()

		mut index_of_eol := util.index(source, `\n`, pos.index, 1)
		excerpt_mid := source#[index_of_eol_above..index_of_eol].clone()

		mut index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
		excerpt_after := source#[index_of_eol..index_of_eol_below].clone()
		mut excerpt := ''
		if excerpt_before.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_before.data) }
		}
		if excerpt_mid.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_mid.data) }
			excerpt_underline := ' '.repeat(pos.index - 1 - index_of_eol_above) +
				'~'.repeat(pos.len)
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
	p.next() // advance just one token after error for now...
}

pub fn (p &Parser) last_error() w.WError {
	return p.errors[p.errors.len - 1]
}

pub fn (p &Parser) done() bool {
	// return p.index >= p.tokens.len
	return p.cur().kind == .eof
}

// cur returns the token currently parsed.
pub fn (p &Parser) cur() token.Token {
	return p.tokens[p.index] or { token.eof() }
}

// next forwards the parser by 1 token and returns current token.
pub fn (mut p Parser) next() token.Token {
	p.index++
	for {
		cur := p.cur()
		if cur.kind in [.whitespace, .nl, .comment] {
			p.index++
			continue
		}
		return cur
	}
	return token.eof()
}

@[params]
pub struct PeekConfig {
pub:
	ignore []token.Kind = [.whitespace, .nl, .comment]
}

pub fn (p &Parser) peek(n i8, config PeekConfig) token.Token {
	mut i := p.index + n
	for {
		peek := p.tokens[i] or { token.eof() }
		if peek.kind in config.ignore {
			if n > 0 {
				i++
			} else {
				i--
			}
			continue
		}
		return peek
	}
	return token.eof()
}

// expect advances to the next token if the current token matches `expect`
// the next token is returned.
pub fn (mut p Parser) expect(expect token.Kind) !token.Token {
	cur := p.cur()
	if expect == cur.kind {
		return p.next()
	}
	return error('(${@FILE_LINE}) expected ".${expect}" got ".${cur.kind}"')
}

pub fn (mut p Parser) expect_any(expects ...token.Kind) !token.Token {
	cur := p.cur()
	for expect in expects {
		if expect == cur.kind {
			return p.next()
		}
	}
	return error('(${@FILE_LINE}) expected any of ${expects} got ".${cur.kind}"')
}

// match advances to the next token if the current token matches `expect`
// the next token is returned.
pub fn (mut p Parser) match(kind token.Kind) bool {
	if kind == p.cur().kind {
		p.next()
		return true
	}
	return false
}

pub fn (mut p Parser) parse() !ast.Stmt {
	mut root := ast.BlockStmt{}
	p.next() // first forward
	for !p.done() {
		root.body << p.stmt()
	}
	return root
}

pub fn (mut p Parser) infer_type_from_expr(expr ast.Expr) ast.Type {
	return match expr {
		ast.ErrorExpr {
			ast.IdentType{
				type: .unknown
			}
		}
		ast.BoolLitExpr {
			ast.IdentType{
				type: .bool
			}
		}
		ast.IntegerLitExpr {
			ast.IdentType{
				type: .i64
			}
		}
		ast.FloatLitExpr {
			ast.IdentType{
				type: .f64
			}
		}
		ast.StringExpr {
			ast.IdentType{
				type: .string
			}
		}
		ast.IdentExpr {
			ast.IdentType{
				type: .unknown
			}
		}
		ast.BinaryExpr {
			// <left> +/-/>/< <right>
			mut typ := w.Type.i8
			if expr.operator.kind in [.and, .or, .not, .boolean_or_assign, .boolean_and_assign,
				.eq, .ne, .gt, .lt, .ge, .le] {
				typ = .bool
			} else {
				typ = p.infer_type_from_expr(expr.left).type
			}
			ast.IdentType{
				type: typ
			}
		}
		ast.PrefixExpr {
			// !/+/-<right>
			mut typ := w.Type.i8
			if expr.operator.kind == .not {
				typ = .bool
			} else {
				typ = p.infer_type_from_expr(expr.right).type
			}
			ast.IdentType{
				type: typ
			}
		}
		ast.AssignExpr {
			// <left> = <right>
			typ := p.infer_type_from_expr(expr.right).type
			ast.IdentType{
				type: typ
			}
		}
		ast.CallExpr {
			ast.IdentType{
				type: .unknown // TODO: figure this out
			}
		}
		ast.FnExpr {
			ast.IdentType{
				type: expr.type
			}
		}
	}
}
