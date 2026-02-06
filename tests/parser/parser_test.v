import w.lexer
import w.parser
import os

const c_tests_root_path = os.join_path(os.real_path(@DIR))

fn run(file string) ! {
	source_code := os.read_file(file)!
	$if dump_source ? {
		eprintln('> test parser source code:')
		eprintln(source_code)
	}
	mut l := lexer.make(source: source_code, file: file)
	// eprintln('lexing "${file}"...')
	tokens := l.lex_all()
	if l.errors.len > 0 {
		mut errors := ''
		for e in l.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}
	mut p := parser.make(
		tokens: tokens
		source: l.buffer
		file:   file
	)

	// eprintln('parsing "${file}"...')
	stmt := p.parse()!
	$if dump_ast ? {
		eprintln('> test parser program AST:')
		program.dump()
	}
	if p.errors.len > 0 {
		mut errors := ''
		for e in p.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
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
