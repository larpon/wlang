// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module main

import os
import flag
import w
import w.ast
import w.facts as _ { Facts }
import w.lexer
import w.parser
import w.errors

@[params]
struct RunConfig {
	dump bool
}

@[params]
struct Options {
	dump  bool
	help  bool     @[short: h]
	paths []string @[tail]
}

fn main() {
	opt, _ := flag.to_struct[Options](arguments(), skip: 1)!
	if opt.help {
		println(flag.to_doc[Options]()!)
		exit(0)
	}
	paths := opt.paths
	if paths.len > 1 {
		println('Usage: w [source_code_or_file.w]')
		exit(64)
	} else if paths.len == 1 {
		file_path_or_code := paths[0]
		if os.is_file(file_path_or_code) {
			w_in := w.Input{
				source: file_path_or_code
				type:   .file
			}
			run(w_in, dump: opt.dump) or {
				eprintln('run failed:\n${err.msg()}')
				exit(1)
			}
		} else {
			w_in := w.Input{
				source: file_path_or_code
				type:   .code
			}
			run(w_in, dump: opt.dump) or {
				eprintln('run failed:\n${err.msg()}')
				exit(1)
			}
		}
	} else {
		panic('fix me error')
	}
}

fn run(input w.Input, config RunConfig) ! {
	wtrace := w.make_trace(.compile_time, 1)
	mut facts := Facts.new()
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('${wtrace.indent('>')} run source code:')
		input.dump()
	}

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		mut w_errors := ''
		for error in l.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	mut p := parser.make(
		wtrace: wtrace
		tokens: tokens
		buffer: l.buffer
		facts:  facts
		mode:   .fmt
	)

	program := p.parse()!
	$if dump_ast ? {
		eprintln('${wtrace.indent('>')} run parsed program AST:')
		program.dump()
	}
	if p.errors.len > 0 {
		mut w_errors := ''
		for error in p.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	mut fmt := ast.Fmt{}
	code := fmt.format(program, l.buffer)
	println(code)
}
