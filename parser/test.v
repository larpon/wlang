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
// * a special `main` for running the `test_` fns is constructed (unless if the `_test.w` is a script)
// * a file with no `test_` fns is considered *a script test* (W script mode)
// * CAT `$import`s `w.test` implicitly

pub const c_test_file_suffix = '_test.w'
pub const c_script_test_file_suffix = '_script_test.w'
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
	has_test_block  bool // has `$test {}` block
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
		if next < tokens.len && tokens[next].kind == .ident
			&& tokens[next].lexeme.starts_with('test_') {
			return true
		}
	}
	return false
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
	input := p.facts.get_input(pos.input_id) or { w.Input{} }
	m := c_test_module
	if p.test_file.fns.len == 0 {
		p.ast.body.insert(0, p.parse_source_stmts('${m}.start(${test_quote(input.source)})',
			pos))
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
			if p.test_file.has_test_block {
				return p.error_stmt('(${@FILE_LINE}) a `_test.w` file can only have one `\$test {}` block',
					pos: start_pos
				)
			}
			p.test_file.has_test_block = true
			parse_test_block_attributes(body_tok.lexeme) or {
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
			return p.error_stmt('(${@FILE_LINE}) `\$test {}` is only allowed in a `_test.w` file without `fn main`',
				pos: start_pos
			)
		}
	}
}

// parse_test_block_attributes returns the `key: value` lines of a `$test {}` block body.
pub fn parse_test_block_attributes(text string) !map[string]string {
	mut attrs := map[string]string{}
	for line in text.split_into_lines() {
		l := strip_test_block_comment(line).trim_space()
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
		if key in attrs {
			return error('duplicate `\$test {}` key `${key}`')
		}
		value := l[colon + 1..].trim_space()
		check_test_block_attribute(key, value)!
		attrs[key] = value
	}
	return attrs
}

// check_test_block_attribute checks the value of the `$test {}` key `key`.
fn check_test_block_attribute(key string, value string) ! {
	match key {
		'backends' {
			names := value.replace(',', ' ').fields()
			if names.len == 0 {
				return error('`\$test {}` key `backends` expects `vm`, `c` or both')
			}
			for name in names {
				if name !in w.c_supported_backends {
					return error('unknown backend `${name}` in `\$test {}` key `backends`, use `vm`, `c` or both')
				}
			}
		}
		'retry' {
			if value == '' || !value.contains_only('0123456789') {
				return error('`\$test {}` key `retry` expects a non-negative integer, got `${value}`')
			}
		}
		'compare' {
			if value !in ['true', 'false'] {
				return error('`\$test {}` key `compare` expects `true` or `false`, got `${value}`')
			}
		}
		else {}
	}
}

// strip_test_block_comment returns `line` without its `//` comment.
fn strip_test_block_comment(line string) string {
	mut quote := u8(0)
	for i, c in line {
		if quote != 0 {
			if c == quote {
				quote = 0
			}
		} else if c == `"` || c == `'` {
			quote = c
		} else if c == `/` && i + 1 < line.len && line[i + 1] == `/`
			&& (i == 0 || line[i - 1] in [` `, `\t`]) {
			return line[..i]
		}
	}
	return line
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
