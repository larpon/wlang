import os
import w
import w.facts as _ { Facts }
import w.lexer
import w.errors

const c_tests_root_path = os.join_path(os.real_path(@DIR))

fn run(file string) ! {
	input := w.Input{
		source: file
		type:   .file
	}
	defer { unsafe { input.free() } }

	mut facts := Facts.new()
	defer { unsafe { facts.free() } }
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('> lexer test source code:')
		input.dump()
	}

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	if l.errors.len > 0 {
		mut w_errors := ''
		for error in l.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
}

fn test_inline_comment_at_eof() {
	input := w.Input{
		source: 'x := 1 // tail comment'
		type:   .code
	}
	defer { unsafe { input.free() } }
	mut facts := Facts.new()
	defer { unsafe { facts.free() } }
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!
	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	assert l.errors.len == 0, 'unexpected lexer errors: ${l.errors}'
	comments := tokens.filter(it.kind == .comment)
	assert comments.len == 1
	assert comments[0].lexeme == '// tail comment'
}

fn test_block_comment_at_eof() {
	input := w.Input{
		source: 'x := 1 /* tail block comment */'
		type:   .code
	}
	defer { unsafe { input.free() } }
	mut facts := Facts.new()
	defer { unsafe { facts.free() } }
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!
	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	assert l.errors.len == 0, 'unexpected lexer errors: ${l.errors}'
	comments := tokens.filter(it.kind == .comment)
	assert comments.len == 1
	assert comments[0].lexeme == '/* tail block comment */'
}

fn test_lexer() {
	tests_root_path := c_tests_root_path
	files := os.walk_ext(tests_root_path, '.w')
	for file in files {
		if os.file_name(file).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}
		run(file) or {
			eprintln('[ERROR] ${file}:\n${err.msg()}')
			panic('[ERROR] The above test failed')
		}
		eprintln('[OK] ${file}')
	}
	assert files.len > 0
	assert true
}

fn test_lexer_error() {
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
		eprintln('[ERROR] ${file}')
		panic('[ERROR] The above test failed')
	}
	assert files.len > 0
}
