// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
// import w.util
import w.token
import w.types
import w.facts as _ { Facts, ScopeKey }

$if time_parser ? || time_all ? {
	import time
}

pub const c_default_ignored_tokens = [token.Kind.whitespace, .nl, .comment]

pub const c_value_type_start_kinds = [token.Kind.ident, .key_fn, .amp, .lsbr, .hash, .key_chan]!

// c_value_end_kinds are the token kinds a value expression can end with.
pub const c_value_end_kinds = [token.Kind.ident, .number, .string, .string_interpolation, .rune,
	.rpar, .rsbr, .rcbr, .key_true, .key_false, .key_nil, .key_none]!

pub fn make(config Config) Parser {
	assert config.facts != unsafe { nil }
	mut ignore := c_default_ignored_tokens.clone()
	if config.mode == .fmt {
		ignore = [.whitespace, .nl]
	}
	mut facts := config.facts
	// if facts == unsafe { nil } {
	// 	facts = Facts.new()
	// facts.default_key()
	// }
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
	fmt    // 1 pass for formatter only
	test   // 1 pass for a `_test.w` file, see `parser/test.v`
}

@[params]
pub struct Config {
pub:
	wtrace    w.Trace
	buffer    []u8
	tokens    []token.Token
	facts     &Facts = unsafe { nil }
	mode      Mode
	reset_key ?ScopeKey
}

pub struct DeclData {
pub mut:
	ident             string
	hints             w.Hints = w.Hints.zero()
	value_token_index int     = -1 // token index of the declared value
}

pub struct State {
pub mut:
	is_inside_scope     bool
	in_field_default    bool // `true` if parsing a struct/union field default value
	in_defer            bool // `true` if parsing a `defer` block body
	defer_uses_returned bool // `true` if `$returned` was parsed in the current `defer` body
	anonymous           int
	decl_stack          []DeclData
	depth               int
	attributes          [4]ast.Attribute
	is_pub              bool // `true` if `pub` is encountered
	// `select`
	in_select_head bool
	selects        int
	prelude        []ast.StmtId
	keep_prelude   bool
	select_values  map[ast.ExprId]bool
	fn_frames      []FnFrame // the fns being parsed
	asserts        int       // `assert` temporaries made
}

pub fn (mut s State) free() {
	unsafe { s.decl_stack.free() }
	unsafe { s.prelude.free() }
	unsafe { s.select_values.free() }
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
	ast                  ast.AST
	facts                &Facts = unsafe { nil }
	errors               []w.WError
	foreign_type_idents  map[string]string // key: `<scope_id>.<ident>` -> `@[foreign: <lib>]`
	foreign_type_names   map[string]bool   // key: `<scope_id>.<ident>` -> bare idents in `foreign_type_idents`
	declared_type_idents map[string]bool
	// For unused import checks
	import_stmt_ids []ast.StmtId
	dotted_idents   map[string]bool // `<ident>.<member>` in the parsed file
	test_file       TestFileInfo    // `.test` mode
}

pub fn (mut p Parser) free() {
	unsafe {
		p.state.free()
		p.ignore.free()
		p.prefix_lu.free()
		p.infix_lu.free()
		p.foreign_type_idents.free()
		p.foreign_type_names.free()
		p.declared_type_idents.free()
		p.import_stmt_ids.free()
		p.dotted_idents.free()
	}
}

fn (mut p Parser) init() {
	if p.facts == unsafe { nil } {
		panic('(${@FILE_LINE}) please provide a Facts instance')
	}
	p.facts.reset_for_pass(key: p.config.reset_key)
	p.register_token_lookups()
	p.ast = ast.AST{}
	p.ast.init_pools()
}

// reset resets the parsers internal state
pub fn (mut p Parser) reset() {
	p.index = -1
	p.mode = .normal
	p.ignore = c_default_ignored_tokens
	p.state = State{}
	p.facts.reset_for_pass(key: p.config.reset_key)
	p.ast = ast.AST{}
	p.ast.init_pools()
	p.import_stmt_ids.clear()
	p.dotted_idents.clear()
	// p.errors.clear()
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

// prev_token_skip_comments returns the token previously parsed, skipping comments (also in `.fmt` mode).
fn (p &Parser) prev_token_skip_comments() token.Token {
	mut i := p.index - 1
	for i >= 0 {
		t := p.tokens[i]
		if t.kind != .comment && t.kind !in p.ignore {
			return t
		}
		i--
	}
	return token.unknown()
}

pub fn (mut p Parser) comment() {
	if p.mode == .fmt {
		// Skip over, but collect, comments
		for p.index >= 0 && p.index < p.tokens.len {
			kind := p.tokens[p.index].kind
			if kind == .comment {
				t := p.tokens[p.index]
				p.ast.comments << ast.Comment{
					pos:      t.pos()
					text:     t.lexeme
					is_block: t.lexeme.starts_with('/*')
				}
			} else if kind !in p.ignore {
				return
			}
			p.index++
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

// at_combined_ident returns `true` if the current token is of `kind` and the next is `.ident` where `<ident>.lexeme == name`.
pub fn (mut p Parser) at_combined_ident(kind token.Kind, name string) bool {
	return p.cur().kind == kind && p.peek(1).kind == .ident && p.peek(1).lexeme == name
}

pub fn (p &Parser) peek(n i8) token.Token {
	mut i := p.index + n
	for {
		peek := p.tokens[i] or { token.eof() }
		if peek.kind in p.ignore || (p.mode == .fmt && peek.kind == .comment) {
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

pub fn (p &Parser) peek_over(n i8, index_limit int) (token.Token, int) {
	mut i := p.index + n
	if i <= index_limit {
		i = index_limit + 1
	}
	for {
		peek := p.tokens[i] or { token.eof() }
		if peek.kind in p.ignore || (p.mode == .fmt && peek.kind == .comment) {
			if n > 0 {
				i++
			} else {
				i--
			}
			continue
		}
		return peek, i
	}
	return token.eof(), -1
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
	return error('expected ".${expect}" got ".${cur.kind}"')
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

pub fn (mut p Parser) parse() !ast.AST {
	$if time_parser ? || time_all ? {
		mut sw_total := time.new_stopwatch()
		defer(fn) {
			// BUG: `if input := ...` option unwrap in a `defer(fn)` block panics V *sigh*
			mut trace := ''
			if p.tokens.len > 0 {
				input_id := p.tokens[0].pos().input_id
				input := p.facts.get_input(input_id) or { w.Input{} }
				trace = '(${input_id}: ${input.trace()})'
			}
			eprintln('${p.config.wtrace.indent('*')} parser ${@FN} took ${sw_total.elapsed().debug().all_after('ion: ')} ${trace}')
		}
	}
	$if trace_parser ? {
		eprintln('${p.config.wtrace.indent('>')} ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"')
		defer(fn) { eprintln('< ${@FN} ${p.mode} prev: "${p.prev().lexeme}" cur: "${p.cur().lexeme}"') }
	}

	p.ast.scope_id = p.facts.cur_scope_id()
	p.next() // first forward
	for !p.done() {
		p.ast.body << p.stmt()
	}
	if p.mode == .test {
		p.test_main()
	}

	if !p.state.attributes.is_empty() {
		idents := p.state.attributes.collect_idents().join(', ')
		p.error('(${@FILE_LINE}) dangling attribute(s) "${idents}" at end of input is not allowed. Attributes must precede declarations',
			pos: p.cur().pos()
		)
	}

	if p.state.is_pub {
		p.error('(${@FILE_LINE}) dangling `pub` at end of input is not allowed. `pub` must precede a declaration',
			pos: p.cur().pos()
		)
	}

	p.register_used_imports() // TODO: find out if this can be done *during* parsing...

	return p.ast
}

// register_used_imports registers `ImportStmt` as `is_referenced` if the alias is referenced in the parsed file.
// This helps CAT report unused imports once comptime (`$if`) resolution decides which branch is used.
fn (mut p Parser) register_used_imports() {
	for stmt_id in p.import_stmt_ids {
		stmt := p.ast.stmt(stmt_id)
		if stmt is ast.ImportStmt {
			if stmt.alias in p.dotted_idents {
				p.ast.set_stmt(stmt_id, ast.ImportStmt{
					...stmt
					is_referenced: true
				})
			}
		}
	}
}

fn (mut p Parser) depth_quirk_workaround() bool {
	return p.state.depth == 0 || (p.state.depth == 1 && p.cur().kind == .lcbr)
}

pub fn (mut p Parser) error_stmt(msg string, error_config w.WErrorConfig) ast.StmtId {
	p.error(msg, error_config)
	return p.ast.make_stmt(ast.ErrorStmt{
		pos:   error_config.pos
		value: p.last_error()
	})
}

pub fn (mut p Parser) error_expr(msg string, error_config w.WErrorConfig) ast.ExprId {
	p.error(msg, error_config)
	return p.ast.make_expr(ast.ErrorExpr{
		pos:   error_config.pos
		value: p.last_error()
	})
}

pub fn (mut p Parser) error_type(msg string, error_config w.WErrorConfig) types.Err {
	p.error(msg, error_config)
	return types.Err{
		// pos:   error_config.pos
		value: p.last_error()
	}
}

pub fn (mut p Parser) error(msg string, error_config w.WErrorConfig) {
	p.errors << w.make_error(.parser, msg, error_config)
	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
	p.next() // advance just one token after error for now...
}

pub fn (p &Parser) make_w_error(msg string, error_config w.WErrorConfig) w.WError {
	return w.make_error(.parser, msg, error_config)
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
	prefix := p.config.wtrace.indent(pre)
	indent := ' '.repeat(p.state.depth)
	custom := if opts.custom != '' { ' ${opts.custom}' } else { '' }
	eprintln('${prefix} ${indent}${fn_name}${custom} ${p.mode} (${p.facts.cur_scope_id()}) prev: "${p.prev().lexeme.replace_each([
		'\n',
		'\\n',
		'\t',
		'\\t',
	])}" cur: "${p.cur().lexeme.replace_each(['\n', '\\n', '\t', '\\t'])}"')
}
