import os
import w
import w.facts as _ { Facts }
import w.lexer
import w.parser
import w.errors

const c_tests_root_path = os.join_path(os.real_path(@DIR))

fn run(file string) ! {
	input := w.Input{
		source: file
		type:   .file
	}

	mut facts := Facts.new()
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('> test parser source code:')
		input.dump()
	}

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, facts: facts)

	tokens := l.lex_all()
	if l.errors.len > 0 {
		mut w_errors := ''
		for error in l.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
	mut p := parser.make(
		tokens: tokens
		buffer: l.buffer
		facts:  facts
	)

	// eprintln('parsing "${file}"...')
	stmt := p.parse()!
	$if dump_ast ? {
		eprintln('> test parser program AST:')
		stmt.dump()
	}
	if p.errors.len > 0 {
		mut w_errors := ''
		for error in p.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
}

fn test_parser() {
	tests_root_path := c_tests_root_path
	files := os.walk_ext(tests_root_path, '.w')
	for file in files {
		if os.file_name(file).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}
		run(file) or {
			eprintln('[ERROR] (parser test) ${file}:\n${err.msg()}')
			panic('[ERROR] (parser test) The above test failed')
		}
		eprintln('[OK] ${file}')
	}
	assert files.len > 0
	assert true
}

fn test_parser_errors() {
	tests_root_path := c_tests_root_path
	files := os.walk_ext(tests_root_path, '.w')
	for file in files {
		if !os.file_name(file).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}
		run(file) or {
			eprintln('[OK] Correctly errored "${err.msg()}"')
			continue
		}
		eprintln('[ERROR] (parser test) ${file}')
		panic('[ERROR] (parser test) The above test failed')
	}
	assert files.len > 0
}
