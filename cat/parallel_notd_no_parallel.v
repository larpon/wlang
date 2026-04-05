// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import runtime
import w
import w.ast
import w.token
import w.facts as _ { Facts, ScopeKey }
import w.lexer
import w.parser

const c_num_parse_workers = runtime.nr_cpus()

enum ParseJobType {
	import
	load
}

struct ParseJob {
	type      ParseJobType
	file_path string
	alias     string
	scope_key ScopeKey
	input_id  w.InputId
}

struct ParseJobResult {
	file_path string
	scope_key ScopeKey
	file      PreParsedFile
}

fn parse_worker(jobs chan ParseJob, results chan ParseJobResult) {
	for {
		job := <-jobs or { break }
		results <- do_parse_job(job)
	}
}

fn do_parse_job(job ParseJob) ParseJobResult {
	input := w.Input{
		source: job.file_path
		type:   .file
	}
	input_u8 := input.to(.buffer_u8) or {
		return ParseJobResult{
			file_path: job.file_path
			scope_key: job.scope_key
			file:      PreParsedFile{
				err: err.msg()
			}
		}
	}

	mut l := lexer.make(input_id: job.input_id, buffer: input_u8.buffer_u8)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		return ParseJobResult{
			file_path: job.file_path
			scope_key: job.scope_key
			file:      PreParsedFile{
				errors: l.errors
			}
		}
	}

	mut facts := Facts.new()
	if job.type == .import {
		facts.module_key(job.alias)
		if job.alias == w.c_builtin_ident {
			facts.key.pop()
		}
	}
	// For imports, scope_key is derived from the alias (set by module_key above).
	// For loads, scope_key is the parent's key passed in the job.
	result_scope_key := if job.type == .import { facts.key } else { job.scope_key }
	reset_key := result_scope_key

	mut p := parser.make(
		tokens:    tokens
		buffer:    l.buffer
		facts:     facts
		reset_key: reset_key
	)
	parsed_ast := p.parse() or {
		return ParseJobResult{
			file_path: job.file_path
			scope_key: result_scope_key
			file:      PreParsedFile{
				facts:  facts
				errors: p.errors
				err:    err.msg()
			}
		}
	}

	return ParseJobResult{
		file_path: job.file_path
		scope_key: result_scope_key
		file:      PreParsedFile{
			ast:    parsed_ast
			facts:  facts
			errors: p.errors
		}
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
				.load {
					inner := code_ast.stmt(stmt.stmt)
					if inner is ast.ExprStmt {
						str_expr := code_ast.expr(inner.expr)
						if str_expr is ast.StringExpr {
							file_path := resolve_load_path(str_expr.value, source_file) or {
								continue
							}
							jobs << ParseJob{
								type:      .load
								file_path: file_path
								scope_key: parent_scope_key
							}
						}
					}
				}
				else {}
			}
		}
	}
	return jobs
}

// parallel_pre_parse pre-parses all reachable $import/$load files in parallel,
// populating c.pre_parsed for use by the comptime stage.
pub fn (mut c Cat) parallel_pre_parse(tokens []token.Token, main_input w.Input) ! {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	source_file := if main_input.type == .file { main_input.source } else { '' }
	initial_jobs := discover_parse_jobs_from_tokens(tokens, source_file, c.facts.key)
	if initial_jobs.len == 0 {
		return
	}

	num_workers := if initial_jobs.len < c_num_parse_workers {
		initial_jobs.len
	} else {
		c_num_parse_workers
	}

	jobs_ch := chan ParseJob{cap: 64}
	results_ch := chan ParseJobResult{cap: 64}

	// Spawn workers
	mut threads := []thread{}
	for _ in 0 .. num_workers {
		threads << spawn parse_worker(jobs_ch, results_ch)
	}

	mut pending := 0
	mut seen := map[string]bool{}

	// Submit initial jobs
	for job in initial_jobs {
		if job.file_path in seen {
			continue
		}
		// Skip builtin - already handled by include_builtin()
		if job.type == .import && job.alias == w.c_builtin_ident {
			continue
		}
		input := w.Input{
			source: job.file_path
			type:   .file
		}
		input_id := c.facts.register_input(input)
		seen[job.file_path] = true
		jobs_ch <- ParseJob{
			...job
			input_id: input_id
		}
		pending++
	}

	// If nothing was actually submitted, shut down immediately
	if pending == 0 {
		jobs_ch.close()
		threads.wait()
		return
	}

	// Collect results and discover new jobs
	for pending > 0 {
		result := <-results_ch
		pending--

		c.pre_parsed[result.file_path] = result.file

		// Discover new jobs from parsed AST (only if no errors)
		if result.file.err == '' && result.file.errors.len == 0 {
			new_jobs := discover_parse_jobs(result.file.ast, result.file_path, result.scope_key)
			for new_job in new_jobs {
				if new_job.file_path in seen {
					continue
				}
				if new_job.type == .import && new_job.alias == w.c_builtin_ident {
					continue
				}
				input := w.Input{
					source: new_job.file_path
					type:   .file
				}
				input_id := c.facts.register_input(input)
				seen[new_job.file_path] = true
				jobs_ch <- ParseJob{
					...new_job
					input_id: input_id
				}
				pending++
			}
		}
	}

	// Shutdown workers
	jobs_ch.close()
	threads.wait()
}
