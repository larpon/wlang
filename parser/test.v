// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w
import w.ast
import w.lexer
import w.token
import w.types

// `.test` mode parses a `_test.w` file so `assert` can get more juicy details attached.
// See also: `w.test` module (`parser/assert.w`)
//
// * `$test { ... }` blocks are checked and then removed
// * a special `main` for running the `test_` fns is constructed
// * CAT `$import`s `w.test` implicitly

pub const c_test_file_suffix = '_test.w'
pub const c_test_import = 'w.test'
pub const c_test_module = 'test'
pub const c_test_ident = 'test' // `$test { ... }`
pub const c_test_attribute_keys = ['backends', 'w_flags', 'os', 'retry', 'skip', 'compare']

struct TestFn {
	name       string
	pos        w.Pos
	has_params bool
	is_result  bool
}

struct TestFileInfo {
mut:
	fns             []TestFn
	testsuite_begin bool
	testsuite_end   bool
}

// is_test_file returns `true` if `path` is a file ending in `_test.w`.
pub fn is_test_file(path string) bool {
	return path.ends_with(c_test_file_suffix)
}

// is_test_source returns `true` if `tokens` declares a `test_` fn but no `fn main`.
pub fn is_test_source(tokens []token.Token) bool {
	mut has_test_fn := false
	for i, tok in tokens {
		if tok.kind != .key_fn {
			continue
		}
		next := next_significant(tokens, i)
		if next >= tokens.len || tokens[next].kind != .ident {
			continue
		}
		name := tokens[next].lexeme
		if name == w.c_main_fn_ident {
			return false
		}
		has_test_fn = has_test_fn || name.starts_with('test_')
	}
	return has_test_fn
}

fn next_significant(tokens []token.Token, i int) int {
	mut j := i + 1
	for j < tokens.len && tokens[j].kind in c_default_ignored_tokens {
		j++
	}
	return j
}

fn (mut p Parser) fn_enter(ident string, is_method_or_anon bool, nr_params int, return_type ?types.Type, pos w.Pos) {
	is_top := p.state.fn_frames.len == 0 && !is_method_or_anon
	is_test := p.mode == .test && is_top && ident.starts_with('test_')
	p.state.fn_frames << FnFrame{
		name:    ident
		is_test: is_test
	}
	if p.mode != .test || !is_top {
		return
	}
	match ident {
		'testsuite_begin' {
			p.test_file.testsuite_begin = true
		}
		'testsuite_end' {
			p.test_file.testsuite_end = true
		}
		else {}
	}
	if !is_test {
		return
	}
	p.test_file.fns << TestFn{
		name:       ident
		pos:        pos
		has_params: nr_params > 0
		is_result:  if rt := return_type { rt is types.ResultType } else { false }
	}
}

fn (mut p Parser) test_main() {
	p.facts.code.is_test = true
	p.dotted_idents[c_test_module] = true
	pos := p.cur().pos()
	if p.test_file.fns.len == 0 {
		p.error('(${@FILE_LINE}) a test file needs at least one `test_` fn', pos: pos)
		return
	}
	for f in p.test_file.fns {
		if f.has_params {
			p.error('(${@FILE_LINE}) test fn `${f.name}` must not take parameters', pos: f.pos)
		}
	}
	if p.errors.len > 0 {
		return
	}
	input := p.facts.get_input(pos.input_id) or { w.Input{} }
	m := c_test_module
	mut src := 'fn main() {\n\t${m}.start(${test_quote(input.source)})\n'
	if p.test_file.testsuite_begin {
		src += '\ttestsuite_begin()\n'
	}
	for f in p.test_file.fns {
		src += '\tif ${m}.fn_start(${test_quote(f.name)}) {\n'
		if f.is_result {
			src += '\t\t${f.name}() or { ${m}.fn_error(${f.pos.line}, err.msg()) }\n'
		} else {
			src += '\t\t${f.name}()\n'
		}
		src += '\t\t${m}.fn_end()\n\t}\n'
	}
	if p.test_file.testsuite_end {
		src += '\ttestsuite_end()\n'
	}
	src += '\t${m}.finish()\n}\n'
	p.ast.body << p.parse_source_stmts(src, pos)
}

fn (mut p Parser) parse_source_stmts(source string, pos w.Pos) []ast.StmtId {
	mut l := lexer.make(wtrace: p.config.wtrace, input_id: pos.input_id, buffer: source.bytes())
	sub_tokens := l.lex_all()
	mut tokens := []token.Token{cap: sub_tokens.len}
	for t in sub_tokens {
		tokens << token.make(t.kind, t.lexeme, w.Pos{
			...pos
			line: pos.line + t.pos().line - 1
		})
	}
	old_tokens := p.tokens
	old_index := p.index
	p.tokens = tokens
	p.index = -1
	p.next()
	mut stmts := []ast.StmtId{}
	for !p.done() {
		stmts << p.stmt()
	}
	p.tokens = old_tokens
	p.index = old_index
	return stmts
}

// test_attributes_stmt parses `$test { key: values ... }`.
fn (mut p Parser) test_attributes_stmt(start_pos w.Pos) ast.StmtId {
	p.expect(.lcbr) or {
		return p.error_stmt('(${@FILE_LINE}) `\$test` expects a `{ ... }` block', pos: start_pos)
	}
	body_tok := p.cur()
	p.expect(.string) or {
		return p.error_stmt('(${@FILE_LINE}) `\$test` block is missing its closing `}`',
			pos: start_pos
		)
	}
	match p.mode {
		.test {
			parse_test_attributes(body_tok.lexeme) or {
				return p.error_stmt('(${@FILE_LINE}) ${err.msg()}', pos: start_pos)
			}
			return p.ast.make_stmt(ast.SemicolonStmt{
				pos: start_pos
			})
		}
		.fmt {
			return p.ast.make_stmt(ast.CBlockStmt{
				pos:     start_pos
				is_test: true
				lines:   body_tok.lexeme.split('\n')
			})
		}
		.normal {
			return p.error_stmt('(${@FILE_LINE}) `\$test {}` is only allowed in a `_test.w` file with `test_` fns and no `fn main`',
				pos: start_pos
			)
		}
	}
}

// parse_test_attributes returns the `key: value` lines of a `$test {}` block body.
pub fn parse_test_attributes(text string) !map[string]string {
	mut attrs := map[string]string{}
	for line in text.split_into_lines() {
		l := line.all_before('//').trim_space()
		if l == '' {
			continue
		}
		colon := l.index(':') or {
			return error('expected `key: value` in `\$test {}`, got `${l}`')
		}
		key := l[..colon].trim_space()
		if key !in c_test_attribute_keys {
			return error('unknown `\$test {}` key `${key}`, use one of ${c_test_attribute_keys.join(', ')}')
		}
		attrs[key] = l[colon + 1..].trim_space()
	}
	return attrs
}

// test_quote returns `s` as a W string literal.
fn test_quote(s string) string {
	mut b := []u8{cap: s.len + 2}
	b << `'`
	for c in s {
		match c {
			`\\` { b << '\\\\'.bytes() }
			`'` { b << "\\'".bytes() }
			`$` { b << '\\x24'.bytes() }
			`\n` { b << '\\n'.bytes() }
			`\t` { b << '\\t'.bytes() }
			`\r` { b << '\\r'.bytes() }
			else { b << c }
		}
	}
	b << `'`
	return b.bytestr()
}
