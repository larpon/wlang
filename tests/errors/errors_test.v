import os
import strings
import w
import w.lexer
import w.parser

const c_tests_root_path = os.join_path(os.real_path(@DIR))

fn run_parser(file string) ![]w.WError {
	source_code := os.read_file(file)!
	$if dump_source ? {
		eprintln('> test parser errors source code:')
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
		eprintln('> test parser errors program AST:')
		program.dump()
	}
	if p.errors.len == 0 {
		return error('expected errors, but parsing succeeded')
	}
	return p.errors
}

fn test_errors() {
	tests_root_path := c_tests_root_path
	files := os.walk_ext(tests_root_path, '.w')
	mut passes := 0
	for file in files {
		if !os.file_name(file).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}

		expected_error_file := file.all_before_last('.w') + '.txt'
		relative_path := file.all_after(tests_root_path).trim_left('/')
		expected_error := os.read_file(expected_error_file)!
		if relative_path.starts_with('parser') {
			parse_errors := run_parser(file) or { panic('[ERROR] expected error: ${err.msg()}') }
			mut error_was_present := false
			for parse_error in parse_errors {
				error_text := parse_error.text
				match_percent := strings.levenshtein_distance_percentage(error_text, expected_error)
				pass_at := 98 // TODO: make these 100% when done with w.WError/w.Pos file index system
				if match_percent >= pass_at {
					eprintln('[PASS] the error in file "${relative_path}" passed at ${match_percent}')
					error_was_present = true
					passes++
					break
				}
			}
			if !error_was_present {
				list := parse_errors.map(it.text).join('\n---\n')
				panic('[ERROR] expected parser error:\n${expected_error}\n---\nThe above was not found in, or did not match close enough to, any of:\n${list}')
			}
		}
	}
	assert passes > 0
	assert files.len > 0
}
