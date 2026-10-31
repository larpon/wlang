// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import w
$import w.ast
$import w.facts
$import w.token
$import w.types

$if @d.time_parser || @d.time_all {
	$import time
}

pub c_value_type_start_kinds :[6]token.Kind: [token.Kind.ident, .key_fn, .amp, .lsbr, .hash, .key_chan]

// c_value_end_kinds are the token kinds a value expression can end with.
pub c_value_end_kinds :[12]token.Kind: [
	token.Kind.ident,
	.number,
	.string,
	.string_interpolation,
	.rune,
	.rpar,
	.rsbr,
	.rcbr,
	.key_true,
	.key_false,
	.key_nil,
	.key_none,
]

pub fn make(config Config) Parser {
	assert config.facts != nil
	p := Parser{
		config:               config
		mode:                 config.mode
		tokens:               config.tokens
		code_ast:             config.code_ast
		facts:                config.facts
		types_reg:            config.types_reg
		errors:               []w.WError{@allocator: config.allocator}
		imports:              []string{@allocator: config.allocator}
		import_stmt_ids:      []ast.StmtId{@allocator: config.allocator}
		dotted_idents:        #[string]bool{@allocator: config.allocator}
		declared_type_idents: []string{@allocator: config.allocator}
		foreign_type_names:   []string{@allocator: config.allocator}
		allocator:            config.allocator
		state:                State{
			decl_stack:    []DeclData{@allocator: config.allocator}
			prelude:       []ast.StmtId{@allocator: config.allocator}
			select_values: #[int]bool{@allocator: config.allocator}
		}
		prefix_lu:            []PrefixFn{len: token.c_kind_count, @allocator: config.allocator}
		infix_lu:             []InfixFn{len: token.c_kind_count, @allocator: config.allocator}
	}

	p.init()
	return p
}

pub enum Mode as u8 {
	normal // 1 pass
	fmt // 1 pass for formatter only
	test // 1 pass for a `_test.w` file, see `parser/test.w`
}

@[params]
pub struct Config {
	wtrace    w.Trace
	tokens    []token.Token
	code_ast  &ast.Ast
	types_reg &types.Types
	facts     &facts.Facts
	mode      Mode
	allocator mem.Allocator
}

pub struct DeclData {
	ident             string
	hints             w.Hints
	value_token_index int = -1 // token index of the declared value
}

pub struct State {
	is_inside_scope     bool
	in_defer            bool // `true` if parsing a `defer` block body
	in_fn_body          bool // `true` if parsing a fn body (gates `pub`)
	defer_uses_returned bool // `true` if `$returned` was parsed in the current `defer` body
	anonymous           int
	decl_stack          []DeclData
	depth               int
	attributes          [4]ast.Attribute
	is_pub              bool // `true` if `pub` is encountered
	in_field_default    bool // `true` if parsing a struct/union field default value
	// `select`
	in_select_head      bool
	selects             int
	prelude             []ast.StmtId
	keep_prelude        bool
	select_values       #[int]bool
	// `.test` mode
	fn_frames           []FnFrame // the fns being parsed
	asserts             int // `assert` temporaries made
}

pub struct Parser {
	config               Config
	mode                 Mode
	index                int = -1
	tokens               []token.Token
	// Lookups
	prefix_lu            []PrefixFn
	infix_lu             []InfixFn
	state                State
	code_ast             &ast.Ast
	facts                &facts.Facts
	types_reg            &types.Types
	errors               []w.WError
	imports              []string
	import_stmt_ids      []ast.StmtId
	dotted_idents        #[string]bool // `<ident>.<member>` in the parsed file
	// `@[foreign: <lib>]`/`@[typedef]` type names and declared type names, so lowercase
	// C type idents are accepted in type position (NOTE: name lists, not V's scoped maps)
	foreign_type_names   []string
	declared_type_idents []string // declared type names `w.is_type_ident` does not know (lower case)
	allocator            mem.Allocator
	test_file            TestFileInfo // `.test` mode
}

// free frees the parser's own resources (not the tokens, and not the shared AST/types/facts).
pub fn (p &Parser) free() {
	p.errors.free()
	p.imports.free()
	p.import_stmt_ids.free()
	p.dotted_idents.free()
	p.declared_type_idents.free()
	p.foreign_type_names.free()
	p.prefix_lu.free()
	p.infix_lu.free()
	p.state.decl_stack.free()
	p.state.prelude.free()
	p.state.select_values.free()
	p.state.fn_frames.free()
	p.test_file.fns.free()
}

// register_used_imports registers `ImportStmt` as `is_referenced` if the alias is referenced in the parsed file.
// This helps CAT report unused imports once comptime (`$if`) resolution decides which branch is used.
fn (p &Parser) register_used_imports() {
	for _, stmt_id in p.import_stmt_ids {
		st := p.code_ast.stmt(stmt_id)
		if st.kind == .import_stmt {
			if st.data.import.alias_name in p.dotted_idents {
				p.code_ast.set_stmt(stmt_id, ast.Stmt{
					kind: st.kind
					pos:  st.pos
					data: ast.StmtData{
						import: ast.ImportData{
							path:          st.data.import.path
							is_file_path:  st.data.import.is_file_path
							alias_name:    st.data.import.alias_name
							is_referenced: true
						}
					}
				})
			}
		}
	}
}

fn (p &Parser) init() {
	if p.code_ast == nil {
		panic('(${@code.file}:${@code.line}) please provide an Ast instance')
	}
	if p.types_reg == nil {
		panic('(${@code.file}:${@code.line}) please provide a Types instance')
	}
	p.code_ast.reserve_memory_for_tokens(p.tokens.len)
	p.register_token_lookups()
}

// is_ignored returns `true` if `k` can be ignored.
@[inline]
pub fn is_ignored(k token.Kind) bool {
	return k.is_ignorable()
}

@[inline]
pub fn (p &Parser) token_at(i int) token.Token {
	if i < 0 || i >= p.tokens.len {
		return token.eof()
	}
	return p.tokens[i]
}

@[inline]
pub fn (p &Parser) done() bool {
	// return p.index >= p.tokens.len
	return p.cur_kind() == .eof
}

// cur_kind returns the kind of the current token, without copying the token.
@[inline]
pub fn (p &Parser) cur_kind() token.Kind {
	if p.mode == .fmt {
		p.comment()
	}
	if p.index < 0 || p.index >= p.tokens.len {
		return .eof
	}
	return (&token.Token(p.tokens.data + isize(p.index) * isize(p.tokens.elem_size))).kind
}

// cur returns the token currently parsed.
pub fn (p &Parser) cur() token.Token {
	if p.mode == .fmt {
		p.comment()
	}
	if p.index < 0 || p.index >= p.tokens.len {
		return token.eof()
	}
	return p.tokens[p.index]
}

// comment skips over, but collects, the comments at the current token (in `.fmt` mode).
// NOTE: port: the host's `ignore` token list is `is_skipped`
pub fn (p &Parser) comment() {
	if p.mode == .fmt {
		// Skip over, but collect, comments
		for p.index >= 0 && p.index < p.tokens.len {
			kind := p.tokens[p.index].kind
			if kind == .comment {
				t := p.tokens[p.index]
				p.code_ast.comments << ast.Comment{
					pos:      t.pos
					text:     t.lexeme.clone(p.code_ast.allocator)
					is_block: t.lexeme.starts_with('/*')
				}
			} else if !p.is_skipped(kind) {
				return
			}
			p.index++
		}
	}
}

// is_skipped returns `true` if `k` is a token `next` steps over: comments are kept in `.fmt` mode
// NOTE: port: the host's `k in p.ignore`
fn (p &Parser) is_skipped(k token.Kind) bool {
	if p.mode == .fmt {
		return k == .whitespace || k == .nl
	}
	return is_ignored(k)
}

// prev returns the token previously parsed.
pub fn (p &Parser) prev() token.Token {
	i := p.index - 1
	for i >= 0 {
		cur := p.token_at(i)
		if is_ignored(cur.kind) {
			i--
			continue
		}
		return cur
	}
	return token.unknown()
}

// next forwards the parser by 1 token while the token is not ignored.
pub fn (p &Parser) next() {
	p.index++
	for {
		kind := p.cur_kind()
		if kind == .lcbr {
			p.state.depth++
		} else if kind == .rcbr {
			p.state.depth--
		}
		if p.is_skipped(kind) {
			p.index++
			continue
		}
		return
	}
}

// at_combined_ident returns `true` if the current token is of `kind` and the next is `.ident` where `<ident>.lexeme == name`.
@[inline]
pub fn (p &Parser) at_combined_ident(kind token.Kind, name string) bool {
	return p.cur_kind() == kind && p.peek_kind(1) == .ident && p.peek(1).lexeme == name
}

// peek_kind is the kind of `peek(n)` (without copying the token).
pub fn (p &Parser) peek_kind(n i8) token.Kind {
	i := p.index + int(n)
	for {
		if i < 0 || i >= p.tokens.len {
			return .eof
		}
		k := (&token.Token(p.tokens.data + isize(i) * isize(p.tokens.elem_size))).kind
		if is_ignored(k) {
			if n > 0 {
				i++
			} else {
				i--
			}
			continue
		}
		return k
	}
	return .eof
}

pub fn (p &Parser) peek(n i8) token.Token {
	i := p.index + n
	for {
		peek := p.token_at(i)
		if is_ignored(peek.kind) {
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

// peek_over returns the first token at, or after, `index_limit + 1` counting `n` from the current index.
@[inline]
pub fn (p &Parser) peek_over(n i8, index_limit int) token.Token {
	return p.token_at(p.peek_over_index(n, index_limit))
}

// peek_over_index is `peek_over` returning the token index instead of the token.
pub fn (p &Parser) peek_over_index(n i8, index_limit int) int {
	i := p.index + n
	if i <= index_limit {
		i = index_limit + 1
	}
	for {
		if is_ignored(p.token_at(i).kind) {
			if n > 0 {
				i++
			} else {
				i--
			}
			continue
		}
		return i
	}
	return -1
}

// check returns `true` if the current token matches `expected`, `false` otherwise.
@[inline]
pub fn (p &Parser) check(expected token.Kind) bool {
	return p.cur_kind() == expected
}

// expect advances to the next token if the current token matches `expect`
// the next token is returned.
pub fn (p &Parser) expect(expect token.Kind) !token.Token {
	kind := p.cur_kind()
	if expect == kind {
		p.next()
		return p.cur()
	}
	return error('expected "${expect}" got "${kind}"'@error)
}

pub fn (p &Parser) expect_any(expects ...token.Kind) !token.Token {
	cur := p.cur()
	for expect in expects {
		if expect == cur.kind {
			p.next()
			return p.cur()
		}
	}
	return error('(${@code.file}:${@code.line}) expected any of ${expects} got "${cur.kind}"'@error)
}

// match advances to the next token if the current token matches `kind`
// the next token is returned.
pub fn (p &Parser) match(kind token.Kind) bool {
	if kind == p.cur_kind() {
		p.next()
		return true
	}
	return false
}

pub fn (p &Parser) parse() {
	$if @d.time_parser || @d.time_all {
		sw_total := time.new_stopwatch()
		defer(fn) {
			eprintln('${p.config.wtrace.indent('*')} parser parse took ${sw_total.elapsed().debug().all_after('ion: ')}')
		}
	}
	p.code_ast.scope_id = p.facts.cur_scope_id()
	p.next() // first forward
	for !p.done() {
		p.code_ast.body << p.stmt()
	}
	if p.mode == .test {
		p.test_main()
	}

	p.register_used_imports() // TODO: find out if this can be done *during* parsing...

	if !p.state.attributes.is_empty() {
		attr_idents := p.state.attributes.collect_idents(p.allocator)
		idents := strings.new_builder(32, p.allocator)
		for i, attr_ident in attr_idents {
			if i > 0 {
				idents.write_string(', ')
			}
			idents.write_string(attr_ident)
		}
		p.record_error('(${@code.file}:${@code.line}) dangling attribute(s) "${idents.clone(p.allocator)}" at end of input is not allowed. Attributes must precede declarations'@error,
			pos: p.cur().pos
		)
	}

	if p.state.is_pub {
		p.record_error('(${@code.file}:${@code.line}) dangling `pub` at end of input is not allowed. `pub` must precede a declaration'@error,
			pos: p.cur().pos
		)
	}
}

pub fn (p &Parser) error_stmt(msg string, error_config w.WErrorConfig) ast.StmtId {
	p.record_error(msg, error_config)
	return p.code_ast.make_stmt(ast.Stmt{kind: .error_stmt, pos: error_config.pos})
}

pub fn (p &Parser) error_expr(msg string, error_config w.WErrorConfig) ast.ExprId {
	p.record_error(msg, error_config)
	return p.code_ast.make_expr(ast.Expr{kind: .error_expr, pos: error_config.pos})
}

// error_type records `msg` and returns the "unknown" TypeId, so type parsing can carry on.
pub fn (p &Parser) error_type(msg string, error_config w.WErrorConfig) types.TypeId {
	p.record_error(msg, error_config)
	return p.types_reg.tid_unknown()
}

// TODO: named `record_error`, not V's `error`: a method named `error` makes `error('...')` call in the same module lose the builtin's filled-in defaults
pub fn (p &Parser) record_error(msg string, error_config w.WErrorConfig) {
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

$load './utils.w'
$load './types.w'
$load './expr.w'
$load './stmt.w'
$load './chan.w'
$load './lookup.w'
$load './test.w'
$load './assert.w'
