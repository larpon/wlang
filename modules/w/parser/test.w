// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.lexer
$import w.token
$import w.types
$import mem

// `.test` mode parses a `_test.w` file so `assert` can get more juicy details attached.
// See also: `w.test` module (`parser/assert.w`)
//
// * `$test { ... }` blocks are checked and then removed
// * a special `main` for running the `test_` fns is constructed (unless if the `_test.w` is a script)
// * a file with no `test_` fns is considered *a script test* (W script mode)
// * CAT `$import`s `w.test` implicitly

pub c_test_file_suffix :: '_test.w'
pub c_script_test_file_suffix :: '_script_test.w'
pub c_test_import :: 'w.test'
pub c_test_module :: 'test'

pub struct TestFn {
	name       string
	pos        w.Pos
	has_params bool
	is_result  bool
}

pub struct TestFileInfo {
	fns             []TestFn
	testsuite_begin bool
	testsuite_end   bool
}

// is_test_file returns `true` if `path` is a file ending in `_test.w`.
pub fn is_test_file(path string) bool {
	return path.ends_with(c_test_file_suffix)
}

// is_test_source returns `true` if `tokens` contains no `fn main`.
pub fn is_test_source(tokens []token.Token) bool {
	for i, tok in tokens {
		if tok.kind != .key_fn {
			continue
		}
		next := next_significant(tokens, i)
		if next >= tokens.len || tokens[next].kind != .ident {
			continue
		}
		if tokens[next].lexeme == w.c_main_fn_ident {
			return false
		}
	}
	return true
}

// has_test_fns returns `true` if `tokens` contains a `test_` fn.
pub fn has_test_fns(tokens []token.Token) bool {
	for i, tok in tokens {
		if tok.kind != .key_fn {
			continue
		}
		next := next_significant(tokens, i)
		if next < tokens.len && tokens[next].kind == .ident && tokens[next].lexeme.starts_with('test_') {
			return true
		}
	}
	return false
}

fn next_significant(tokens []token.Token, i int) int {
	j := i + 1
	for j < tokens.len && is_ignored(tokens[j].kind) {
		j++
	}
	return j
}

fn (p &Parser) fn_enter(ident string, is_method_or_anon bool, nr_params int, return_type types.TypeId, pos w.Pos) {
	is_top := p.state.fn_frames.len == 0 && !is_method_or_anon
	is_test := p.mode == .test && is_top && ident.starts_with('test_')
	p.state.fn_frames << FnFrame{
		name:    ident
		is_test: is_test
	}
	if p.mode != .test || !is_top {
		return
	}
	if ident == 'testsuite_begin' {
		p.test_file.testsuite_begin = true
	} else if ident == 'testsuite_end' {
		p.test_file.testsuite_end = true
	}
	if !is_test {
		return
	}
	p.test_file.fns << TestFn{
		name:       ident
		pos:        pos
		has_params: nr_params > 0
		is_result:  return_type != types.c_tid_nothing && p.types_reg.kind_of(return_type) == .result
	}
}

fn (p &Parser) test_main() {
	al := p.allocator
	p.facts.code.is_test = true
	p.dotted_idents[c_test_module] = true
	pos := p.cur().pos
	input := p.facts.get_input(pos.input_id) or { w.Input{} }
	m := c_test_module
	if p.test_file.fns.len == 0 {
		start := p.parse_source_stmts('${m}.start(${test_quote(input.source, al)})'@(al), pos)
		p.code_ast.body.insert(0, start[0])
		return
	}
	has_errors := false
	for _, f in p.test_file.fns {
		if f.has_params {
			p.record_error('(${@code.file}:${@code.line}) test fn `${f.name}` must not take parameters'@error,
				pos: f.pos
			)
			has_errors = true
		}
	}
	if has_errors {
		return
	}
	lines := []string{@allocator: al}
	lines << 'fn main() {'
	lines << '\t${m}.start(${test_quote(input.source, al)})'@(al)
	if p.test_file.testsuite_begin {
		lines << '\ttestsuite_begin()'
	}
	for _, f in p.test_file.fns {
		lines << '\tif ${m}.fn_start(${test_quote(f.name, al)}) {'@(al)
		if f.is_result {
			lines << '\t\t${f.name}() or { ${m}.fn_error(${f.pos.line}, err.msg()) }'@(al)
		} else {
			lines << '\t\t${f.name}()'@(al)
		}
		lines << '\t\t${m}.fn_end()'@(al)
		lines << '\t}'
	}
	if p.test_file.testsuite_end {
		lines << '\ttestsuite_end()'
	}
	lines << '\t${m}.finish()'@(al)
	lines << '}'
	for _, sid in p.parse_source_stmts(lines.join('\n', al), pos) {
		p.code_ast.body << sid
	}
}

fn (p &Parser) parse_source_stmts(source string, pos w.Pos) []ast.StmtId {
	l := lexer.make(
		wtrace:    p.config.wtrace
		input_id:  pos.input_id
		buffer:    p.code_ast.own_buf(source.bytes(p.allocator))
		allocator: p.allocator
	)
	sub_tokens := l.lex_all()
	tokens := []token.Token{cap: int(sub_tokens.len), @allocator: p.allocator}
	for _, t in sub_tokens {
		tokens << token.make(t.kind, t.lexeme, w.Pos{
			...pos
			line: pos.line + t.pos.line - 1
		})
	}
	old_tokens := p.tokens
	old_index := p.index
	p.tokens = tokens
	p.index = -1
	p.next()
	stmts := []ast.StmtId{@allocator: p.allocator}
	for !p.done() {
		stmts << p.stmt()
	}
	p.tokens = old_tokens
	p.index = old_index
	return stmts
}

// test_attributes_stmt parses `$test { key: values ... }`.
fn (p &Parser) test_attributes_stmt(start_pos w.Pos) ast.StmtId {
	p.expect(.lcbr) or {
		return p.error_stmt('(${@code.file}:${@code.line}) `\$test` expects a `{ ... }` block'@error, pos: start_pos)
	}
	body_tok := p.cur()
	p.expect(.string) or {
		return p.error_stmt('(${@code.file}:${@code.line}) `\$test` block is missing its closing `}`'@error,
			pos: start_pos
		)
	}

	p.state.depth--
	if p.mode == .test {
		check_test_attributes(body_tok.lexeme, p.allocator) or {
			return p.error_stmt('(${@code.file}:${@code.line}) ${err.msg()}'@error, pos: start_pos)
		}
		return p.code_ast.make_stmt(ast.Stmt{
			kind: .semicolon
			pos:  start_pos
		})
	}
	if p.mode == .normal {
		return p.error_stmt('(${@code.file}:${@code.line}) `\$test {}` is only allowed in a `_test.w` file without `fn main`'@error,
			pos: start_pos
		)
	}
	lines := []string{@allocator: p.allocator}
	for _, line in body_tok.lexeme.split('\n', p.allocator) {
		lines << p.code_ast.own(line)
	}
	return p.code_ast.make_stmt(ast.Stmt{
		kind: .c_block
		pos:  start_pos
		data: ast.StmtData{
			cblock: ast.CBlockData{
				is_test: true
				lines:   lines
			}
		}
	})
}

// check_test_attributes checks `key: value` lines of `$test {}` block.
pub fn check_test_attributes(text string, al mem.Allocator) ! {
	for _, line in text.split_into_lines(al) {
		l := line.all_before('//', al).trim_space(al)
		if l == '' {
			continue
		}
		colon := l.index(':') or { return error('expected `key: value` in `$test {}`, got `${l}`'@error) }
		key := l.substr(0, colon, al).trim_space(al)
		if key != 'backends' && key != 'w_flags' && key != 'os' && key != 'retry' && key != 'skip' && key != 'compare' {
			return error('unknown `$test {}` key `${key}`, use one of backends, w_flags, os, retry, skip, compare'@error)
		}
	}
}

// test_quote returns `s` as a W string literal.
fn test_quote(s string, al mem.Allocator) string {
	b := []u8{cap: int(s.len) + 2, @allocator: al}
	b << u8(`'`)
	for k in 0..int(s.len) {
		c := s.str[k]
		if c == `\\` {
			b << u8(`\\`)
			b << u8(`\\`)
		} else if c == `'` {
			b << u8(`\\`)
			b << u8(`'`)
		} else if c == `$` {
			b << u8(`\\`)
			b << u8(`x`)
			b << u8(`2`)
			b << u8(`4`)
		} else if c == `\n` {
			b << u8(`\\`)
			b << u8(`n`)
		} else if c == `\t` {
			b << u8(`\\`)
			b << u8(`t`)
		} else if c == `\r` {
			b << u8(`\\`)
			b << u8(`r`)
		} else {
			b << c
		}
	}
	b << u8(`'`)
	return string{
		str: b.data
		len: u32(b.len)
	}
}
