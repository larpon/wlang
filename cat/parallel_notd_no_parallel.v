// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import runtime
import w
import w.token
import w.facts as _ { Facts, ScopeKey }
import w.lexer
import w.parser

const c_num_parse_workers = runtime.nr_cpus()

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
	wtrace := job.wtrace
	mut l := lexer.make(input_id: job.input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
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
	unsafe { facts.set_input_parallel_use_only(job.input_id, input) }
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
		wtrace:    wtrace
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

fn (mut c Cat) parse_job_key(job ParseJob) string {
	if job.type != .import {
		return job.alias
	}
	return c.module_key_for_file(job.file_path, job.alias)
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
			alias:    c.parse_job_key(job)
			wtrace:   c.wtrace.bump_level()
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
			new_jobs := discover_parse_jobs(result.file.ast, result.file_path)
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
					alias:    c.parse_job_key(new_job)
					wtrace:   c.wtrace.bump_level()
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
