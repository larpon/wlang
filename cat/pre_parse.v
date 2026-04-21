// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The CAT: "Check And Transform"
module cat

import w
import w.ast
// import w.dag
import w.token
import w.facts as _ { Facts, ScopeKey }
// import w.types
import w.lexer
import w.parser

$if time_cat ? || time_all ? {
	import time
}

@[params]
pub struct PreParseConfig {
pub:
	include_builtin bool
	parallel        bool = true
}

pub struct PreParsedFile {
pub:
	ast    ast.AST
	facts  &Facts = unsafe { nil }
	errors []w.WError
	err    string // fatal error message (empty = success)
}

enum ParseJobType {
	import
	load
}

struct ParseJob {
	wtrace    w.Trace
	type      ParseJobType
	file_path string
	alias     string
	scope_key ScopeKey = ScopeKey.default()
	input_id  w.InputId
}

pub fn (mut c Cat) pre_parse(tokens []token.Token, config PreParseConfig) ! {
	assert c.facts != unsafe { nil }
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	assert tokens.len > 0
	// Get input from pos of first token
	input_id := tokens[0].pos().input_id

	if config.include_builtin {
		c.include_builtin()!
	}

	$if !no_parallel ? {
		if config.parallel {
			input := c.facts.get_input(input_id) or {
				return error('(${@FILE_LINE}) could not locate input from id "${input_id}"')
			}
			c.parallel_pre_parse(tokens, input)!
		}
	}

	source_file := c.facts.get_input(input_id) or { w.Input{} }
	source_path := if source_file.type == .file { source_file.source } else { '' }

	// Pre-register types from $load directives so the main file's parser can see them.
	pre_load_types(c.wtrace, tokens, source_path, mut c.facts, c.facts.key)

	// TODO: this feels like a dumb hack :( - tokens are iterated twice
	// Pre-register import aliases and merge module scopes so the parser
	// can resolve imported types during normal parsing (e.g. for receiver injection).
	for job in discover_parse_jobs_from_tokens(tokens, source_path, c.facts.key) {
		if job.type != .import {
			continue
		}
		if job.alias !in c.facts.stats.all_imports {
			c.facts.stats.all_imports << job.alias
		}
		cached := c.pre_parsed[job.file_path] or { continue }
		if cached.facts == unsafe { nil } || cached.err != '' || cached.errors.len > 0 {
			continue
		}
		module_scope_prefix := w.c_global_ident + '.' + job.alias
		for scope_id, scope in cached.facts.scopes {
			if scope_id.starts_with(module_scope_prefix) && scope_id !in c.facts.scopes {
				c.facts.scopes[scope_id] = scope
			}
		}
	}
}

// pre_load_types scans tokens for `$load` directives and pre-register their top-level types.
fn pre_load_types(wtrace w.Trace, tokens []token.Token, source_file string, mut facts Facts, reset_key ScopeKey) {
	jobs := discover_parse_jobs_from_tokens(tokens, source_file, reset_key)
	for job in jobs {
		if job.type != .load {
			continue
		}
		input := w.Input{
			source: job.file_path
			type:   .file
		}
		input_u8 := input.to(.buffer_u8) or { continue }
		input_id := facts.register_input(input)

		mut l := lexer.make(
			wtrace:   wtrace.bump_level()
			input_id: input_id
			buffer:   input_u8.buffer_u8
		)
		load_tokens := l.lex_all()
		if l.errors.len > 0 {
			continue
		}

		mut p := parser.make(
			wtrace:    wtrace.bump_level()
			tokens:    load_tokens
			buffer:    l.buffer
			facts:     facts
			reset_key: reset_key
		)
		p.parse_types()
	}
}

// string_token_value returns the string content of a token, stripping its delimiter.
fn string_token_value(tok token.Token) string {
	if tok.lexeme.len < 2 {
		return tok.lexeme
	}
	delim := tok.lexeme[0].ascii_str()
	return tok.lexeme.trim(delim)
}

// next_meaningful returns the index of the next non-ignored token at or after start.
fn next_meaningful(tokens []token.Token, start int) int {
	mut i := start
	for i < tokens.len && tokens[i].kind in parser.c_default_ignored_tokens {
		i++
	}
	return i
}

// scan_alias looks for an optional `as <ident>` clause starting after the given index.
fn scan_alias(tokens []token.Token, after int) ?string {
	ai := next_meaningful(tokens, after)
	if ai < tokens.len && tokens[ai].kind == .key_as {
		li := next_meaningful(tokens, ai + 1)
		if li < tokens.len && tokens[li].kind == .ident {
			return tokens[li].lexeme
		}
	}
	return none
}

// discover_parse_jobs_from_tokens scans a token slice for $import/$load and returns ParseJobs.
fn discover_parse_jobs_from_tokens(tokens []token.Token, source_file string, parent_scope_key ScopeKey) []ParseJob {
	mut jobs := []ParseJob{}
	mut i := 0
	for i < tokens.len {
		if tokens[i].kind == .dollar {
			ni := next_meaningful(tokens, i + 1)
			if ni < tokens.len && tokens[ni].kind == .ident {
				match tokens[ni].lexeme {
					'import' {
						si := next_meaningful(tokens, ni + 1)
						if si < tokens.len {
							src := tokens[si]
							mut alias := ''
							mut file_path := ''
							if src.kind == .ident {
								alias = scan_alias(tokens, si + 1) or { src.lexeme }
								file_path = resolve_import_path_from_ident(src.lexeme) or {
									i++
									continue
								}
							} else if src.kind == .string {
								alias = scan_alias(tokens, si + 1) or {
									i++
									continue
								}
								file_path = resolve_import_path_from_string(string_token_value(src),
									source_file) or {
									i++
									continue
								}
							}
							if file_path != '' && alias != '' {
								jobs << ParseJob{
									type:      .import
									file_path: file_path
									alias:     alias
								}
							}
						}
						i = ni
					}
					'load' {
						si := next_meaningful(tokens, ni + 1)
						if si < tokens.len && tokens[si].kind == .string {
							file_path := resolve_load_path(string_token_value(tokens[si]),
								source_file) or {
								i++
								continue
							}
							jobs << ParseJob{
								type:      .load
								file_path: file_path
								scope_key: parent_scope_key
							}
						}
						i = ni
					}
					else {}
				}
			}
		}
		i++
	}
	return jobs
}

// discover_parse_jobs scans a parsed AST for $import/$load statements and returns ParseJobs.
fn discover_parse_jobs(code_ast ast.AST, source_file string, parent_scope_key ScopeKey) []ParseJob {
	// OPTIMIZE: do not traverse if no `$load` or `$import` statements present, use facts stat counts?
	mut jobs := []ParseJob{}
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		if stmt is ast.CompTimeStmt {
			match stmt.ident {
				.import {
					inner := code_ast.stmt(stmt.stmt)
					if inner is ast.ImportStmt {
						alias := inner.alias
						file_path := resolve_import_path(code_ast, inner, source_file) or {
							continue
						}
						jobs << ParseJob{
							type:      .import
							file_path: file_path
							alias:     alias
						}
					}
				}
				// TODO: this branch is currently unused (due to pre-parsing of types?) but may be handy for future bugs
				// .load {
				// 	inner := code_ast.stmt(stmt.stmt)
				// 	if inner is ast.ExprStmt {
				// 		str_expr := code_ast.expr(inner.expr)
				// 		if str_expr is ast.StringExpr {
				// 			file_path := resolve_load_path(str_expr.value, source_file) or {
				// 				continue
				// 			}
				// 			jobs << ParseJob{
				// 				type:      .load
				// 				file_path: file_path
				// 				scope_key: parent_scope_key
				// 			}
				// 		}
				// 	}
				// }
				else {}
			}
		}
	}
	return jobs
}
