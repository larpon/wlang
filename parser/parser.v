module parser

import w
import w.ast
import w.util
import w.token
import w.types
import w.facts as _ { Facts, Scope }

$if time_parser ? || time_all ? {
	import time
}

pub const c_default_ignored_tokens = [token.Kind.whitespace, .nl, .comment]

pub fn make(config Config) Parser {
	mut ignore := c_default_ignored_tokens.clone()
	if config.mode == .fmt {
		ignore = [.whitespace, .nl]
	}
	mut facts := config.facts
	if facts == unsafe { nil } {
		facts = Facts.new()
		facts.default_key()
	}
	mut p := Parser{
		mode:   config.mode
		config: config
		tokens: config.tokens
		ignore: ignore
		facts:  facts
	}
	p.init()
	return p
}

pub enum Mode as u8 {
	normal // 1 pass
	types  // 2 sub passes
	fmt    // 1 pass for formatter only
}

@[params]
pub struct Config {
pub:
	file   string
	source []u8
	tokens []token.Token
	facts  &Facts = unsafe { nil }
	mode   Mode
}

pub struct DeclData {
pub mut:
	ident string
	hints ast.Hints = ast.Hints.zero()
}

pub struct State {
pub mut:
	types_pass      u8
	is_inside_scope bool
	anonymous       int
	decl_stack      []DeclData
	depth           int
}

pub struct Parser {
pub:
	config Config
mut:
	mode   Mode
	index  int = -1
	tokens []token.Token
	ignore []token.Kind = c_default_ignored_tokens
	// Lookups
	prefix_lu map[token.Kind]PrefixFn
	infix_lu  map[token.Kind]InfixFn
	//
	state State
pub mut:
	facts  &Facts = unsafe { nil }
	errors []w.WError
}

fn (mut p Parser) init() {
	if p.facts == unsafe { nil } {
		panic('(${@FILE_LINE}) please provide a Facts instance')
	}
	p.facts.reset_key()
	p.register_token_lookups()
}

// reset resets the parsers internal state
pub fn (mut p Parser) reset() {
	p.index = -1
	p.mode = .normal
	p.ignore = c_default_ignored_tokens
	p.state = State{}
	p.facts.reset_key()
	p.facts.solver.reset()
	// p.errors.clear()
}

pub fn (mut p Parser) scope() &Scope {
	return p.facts.scope(p.facts.key)
}

pub fn (mut p Parser) done() bool {
	// return p.index >= p.tokens.len
	return p.cur().kind == .eof
}

// cur returns the token currently parsed.
pub fn (mut p Parser) cur() token.Token {
	p.comment()
	return p.tokens[p.index] or { token.eof() }
}

// prev returns the token previously parsed.
pub fn (mut p Parser) prev() token.Token {
	unknown := token.unknown()
	mut i := p.index
	i--
	for {
		p.comment()
		cur := p.tokens[i] or { unknown }
		if cur.kind in p.ignore {
			i--
			continue
		}
		return cur
	}
	return unknown
}

pub fn (mut p Parser) comment() {
	if p.mode == .fmt {
		mut t := p.tokens[p.index] or { token.eof() }
		for t.kind == .comment {
			// TODO: record comment by position or use some token index anchor?
			p.index++
			t = p.tokens[p.index] or { token.eof() }
			// if t.kind == .lcbr {
			// 	p.state.depth++
			// } else if t.kind == .rcbr {
			// 	p.state.depth--
			// }
			if t.kind in p.ignore {
				p.index++
				continue
			}
		}
	}
}

// next forwards the parser by 1 token while the token is not ignored, then return it.
pub fn (mut p Parser) next() token.Token {
	p.index++
	for {
		cur := p.cur()
		if cur.kind == .lcbr {
			p.state.depth++
		} else if cur.kind == .rcbr {
			p.state.depth--
		}
		if cur.kind in p.ignore {
			p.index++
			continue
		}
		return cur
	}
	return token.eof()
}

pub fn (p &Parser) peek(n i8) token.Token {
	mut i := p.index + n
	for {
		peek := p.tokens[i] or { token.eof() }
		if peek.kind in p.ignore { //}|| (p.mode == .fmt && peek.kind == .comment) {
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

// check returns `true` if the current token matches `expected`, `false` otherwise.
pub fn (mut p Parser) check(expected token.Kind) bool {
	return p.cur().kind == expected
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

// match advances to the next token if the current token matches `kind`
// the next token is returned.
pub fn (mut p Parser) match(kind token.Kind) bool {
	if kind == p.cur().kind {
		p.next()
		return true
	}
	return false
}

pub fn (mut p Parser) parse_types() {
	$if time_parser ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> parser ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
	$if trace_parser ? {
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) {
			eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
			eprintln('--- TYPES PARSED ---')
		}
	}
	previous_mode := p.mode

	p.reset()
	p.mode = .types
	p.state.types_pass = 1
	p.next() // first forward
	for !p.done() {
		p.stmt()
	}

	p.reset()
	p.mode = .types
	p.state.types_pass = 2
	p.next() // first forward
	for !p.done() {
		p.stmt()
	}

	p.mode = previous_mode
	p.errors.clear()
}

pub fn (mut p Parser) parse() !ast.AST {
	$if time_parser ? || time_all ? {
		mut sw_total := time.new_stopwatch()
		defer(fn) { eprintln('> parser ${@FN} took ${sw_total.elapsed().debug().all_after('ion: ')}') }
	}
	p.parse_types()
	$if trace_parser ? {
		eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}
	$if time_parser ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> parser ${@FN} AST took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
	p.reset()
	p.mode = .normal
	mut code_ast := ast.AST{
		scope_id: p.facts.key.id()
	}
	p.next() // first forward
	for !p.done() {
		code_ast.body << p.stmt()
	}

	return code_ast
}

fn (mut p Parser) skip() bool {
	skip := p.mode == .types && p.state.depth > 0
	if skip {
		for !p.done() {
			tok := p.next()
			$if trace_parser ? {
				eprintln('> ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
				defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
			}
			if p.state.depth > 0 {
				continue
			}

			if tok.kind == .rcbr {
				// p.next()
				return skip
			}
		}
	}
	return skip
}

fn (mut p Parser) depth_quirk_workaround() bool {
	return p.state.depth == 0 || (p.state.depth == 1 && p.cur().kind == .lcbr)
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

pub fn (mut p Parser) error_type(msg string, error_config ErrorConfig) types.Err {
	p.error(msg, error_config)
	return types.Err{
		// pos:   error_config.pos
		value: p.last_error()
	}
}

pub fn (mut p Parser) error(msg string, error_config ErrorConfig) {
	p.errors << p.make_w_error(msg, error_config)
	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
	p.next() // advance just one token after error for now...
}

pub fn (p &Parser) make_w_error(msg string, error_config ErrorConfig) w.WError {
	details := error_config.details
	mut text := msg
	if p.config.source.len > 0 {
		// TODO: yuk-sauce but good enough for now
		source := p.config.source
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
	return w.WError{
		origin:   .parser
		text:     text
		location: w.Location{
			path: if p.config.file != '' { p.config.file } else { '<memory>' }
			pos:  error_config.pos
		}
		details:  details
	}
}

pub fn (p &Parser) last_error() w.WError {
	return p.errors[p.errors.len - 1]
}

@[params; if trace_parser ?]
struct TraceOptions {
	custom string
}

@[if trace_parser ?]
pub fn (mut p Parser) trace(pre string, fn_name string, opts TraceOptions) {
	indent := ' '.repeat(p.state.depth)
	custom := if opts.custom != '' { ' ${opts.custom}' } else { '' }
	eprintln('${pre} ${indent}${fn_name}${custom} ${p.mode} (${p.facts.cur_scope_id()}) prev: "${p.prev().lexeme.replace_each([
		'\n',
		'\\n',
		'\t',
		'\\t',
	])}" cur: "${p.cur().lexeme.replace_each(['\n', '\\n', '\t', '\\t'])}"')
}
