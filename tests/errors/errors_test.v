import os
import strings
import w
import w.build
import w.facts as _ { Facts }
import w.lexer
import w.parser
import w.cat
import w.errors

const c_tests_root_path = os.real_path(@DIR)

const c_chunk_size = 8

const c_range_env = 'W_TEST_ERRORS_TEST_RANGE'

const c_passes_prefix = '[PASSES] '

fn run_lexer(file string) ![]w.WError {
	input := w.Input{
		source: file
		type:   .file
	}

	wtrace := w.make_trace(.run_time, 1)
	mut facts := Facts.new()
	defer { unsafe { facts.free() } }
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('> test lexer errors source code:')
		input.dump()
	}

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	if l.errors.len == 0 {
		return error('expected errors, but lexing succeeded for "${file}"')
	}
	mut w_errors := []w.WError{}
	for error in l.errors {
		w_errors << w.WError{
			...error
			text: errors.pretty(facts, error)
		}
	}
	return w_errors
}

fn run_parser(file string) ![]w.WError {
	input := w.Input{
		source: file
		type:   .file
	}

	wtrace := w.make_trace(.run_time, 1)
	mut facts := Facts.new()
	defer { unsafe { facts.free() } }
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('> test parser errors source code:')
		input.dump()
	}

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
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
	)

	// eprintln('parsing "${file}"...')
	code_ast := p.parse()!
	$if dump_ast ? {
		eprintln('> test parser errors program AST:')
		code_ast.dump()
	}
	if p.errors.len == 0 {
		return error('expected errors, but lexing and parsing succeeded for "${file}"')
	}

	mut w_errors := []w.WError{}
	for error in p.errors {
		w_errors << w.WError{
			...error
			text: errors.pretty(facts, error)
		}
	}
	return w_errors
}

fn run_cat(file string) ![]w.WError {
	input := w.Input{
		source: file
		type:   .file
	}

	wtrace := w.make_trace(.run_time, 1)
	mut facts := Facts.new()
	defer { unsafe { facts.free() } }
	env := w.BuildEnv{}
	facts.env = &env
	mut acat := cat.make(facts: facts, wtrace: wtrace)
	defer { unsafe { acat.free() } }

	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('> test cat errors source code:')
		input.dump()
	}

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	if l.errors.len > 0 {
		mut w_errors := ''
		for error in l.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	acat.pre_parse(tokens, cat.PreParseConfig{ include_builtin: true })!

	mut p := parser.make(
		wtrace: wtrace
		tokens: tokens
		buffer: l.buffer
		facts:  facts
	)

	// eprintln('parsing "${file}"...')
	mut code_ast := p.parse()!
	$if dump_ast ? {
		eprintln('> test cat errors parsed AST:')
		stmt.dump()
	}
	if p.errors.len > 0 {
		mut w_errors := ''
		for error in p.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	acat.finalize(mut code_ast)!

	$if dump_program ? {
		eprintln('> test cat errors final ${code_ast.type} AST:')
		code_ast.dump()
	}
	if code_ast.errors.len == 0 {
		return error('expected errors, but lexing, parsing and cat succeeded for "${file}"')
	}
	mut w_errors := []w.WError{}
	for error in code_ast.errors {
		w_errors << w.WError{
			...error
			text: errors.pretty(facts, error)
		}
	}
	return w_errors
}

struct PanicRun {
	backend string
	output  string
}

// run_panic runs `file` on each backend and returns the panic outputs.
fn run_panic(w_bin string, file string) ![]PanicRun {
	mut runs := []PanicRun{}
	for backend in ['vm', 'c'] {
		res := os.execute('"${w_bin}" -b ${backend} run "${file}"')
		if res.exit_code == 0 {
			return error('expected `panic` for "${file}" on the ${backend} backend, but program exited with code 0')
		}
		if res.output.contains('V panic:') {
			return error('expected W panic for "${file}" on the ${backend} backend, but program produced a V panic:\n${res.output}')
		}
		runs << PanicRun{
			backend: backend
			output:  res.output
		}
	}
	return runs
}

fn run_files(files []string) !int {
	tests_root_path := c_tests_root_path
	w_bin_for_testing_w_panics := build.w(name: 'w_for_errors_panic_tests') or { panic(err) }

	pass_at := 95 // TODO: make these 100% when done with w.WError/w.Pos file index system
	mut last_match_percent := 0.0
	mut passes := 0
	for file in files {
		if !os.file_name(file).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}

		expected_error_file := file.all_before_last('.w') + '.txt'
		relative_path := file.all_after(tests_root_path).trim_left('/')
		expected_error := os.read_file(expected_error_file)!
		if relative_path.starts_with('panic') {
			panic_runs := run_panic(w_bin_for_testing_w_panics, file) or {
				panic('[ERROR] expected panic: ${err.msg()}')
			}
			for run in panic_runs {
				match_percent := strings.levenshtein_distance_percentage(run.output, expected_error)
				last_match_percent = match_percent
				if match_percent < pass_at {
					panic('[ERROR] expected panic output in "${relative_path}" on the ${run.backend} backend:\n${expected_error}\n---\nThe above did not match (${match_percent} < ${pass_at}) close enough to:\n${run.output}')
				}
			}
			eprintln('[PASS] the panic in file "${relative_path}" passed on ${panic_runs.map(it.backend).join(', ')}')
			passes++
		} else if relative_path.starts_with('cat') {
			cat_errors := run_cat(file) or { panic('[ERROR] expected error: ${err.msg()}') }
			mut error_was_present := false
			for cat_error in cat_errors {
				error_text := cat_error.text
				match_percent := strings.levenshtein_distance_percentage(error_text, expected_error)
				last_match_percent = match_percent
				if match_percent >= pass_at {
					eprintln('[PASS] the error in file "${relative_path}" passed at ${match_percent}')
					error_was_present = true
					passes++
					break
				}
			}
			if !error_was_present {
				list := cat_errors.map(it.text).join('\n---\n')
				panic('[ERROR] expected cat error in "${relative_path}":\n${expected_error}\n---\nThe above was not found in, or did not match (${last_match_percent} < ${pass_at}) close enough to, any of:\n${list}')
			}
		} else if relative_path.starts_with('parser') {
			parse_errors := run_parser(file) or { panic('[ERROR] expected error: ${err.msg()}') }
			mut error_was_present := false
			for parse_error in parse_errors {
				error_text := parse_error.text
				match_percent := strings.levenshtein_distance_percentage(error_text, expected_error)
				last_match_percent = match_percent
				if match_percent >= pass_at {
					eprintln('[PASS] the error in file "${relative_path}" passed at ${match_percent}')
					error_was_present = true
					passes++
					break
				}
			}
			if !error_was_present {
				list := parse_errors.map(it.text).join('\n---\n')
				panic('[ERROR] expected parser error in "${relative_path}":\n${expected_error}\n---\nThe above was not found in, or did not match (${last_match_percent} < ${pass_at}) close enough to, any of:\n${list}')
			}
		} else if relative_path.starts_with('lexer') {
			lexer_errors := run_lexer(file) or { panic('[ERROR] expected error: ${err.msg()}') }
			mut error_was_present := false
			for lexer_error in lexer_errors {
				error_text := lexer_error.text
				match_percent := strings.levenshtein_distance_percentage(error_text, expected_error)
				last_match_percent = match_percent
				if match_percent >= pass_at {
					eprintln('[PASS] the error in file "${relative_path}" passed at ${match_percent}')
					error_was_present = true
					passes++
					break
				}
			}
			if !error_was_present {
				list := lexer_errors.map(it.text).join('\n---\n')
				panic('[ERROR] expected lexer error in "${relative_path}":\n${expected_error}\n---\nThe above was not found in, or did not match (${last_match_percent} < ${pass_at}) close enough to, any of:\n${list}')
			}
		} else {
			panic('[ERROR] expected test path "${relative_path}"')
		}
	}
	return passes
}

fn test_errors() {
	files := os.walk_ext(c_tests_root_path, '.w')
	assert files.len > 0

	if range := os.getenv_opt(c_range_env) {
		start := range.all_before(':').int()
		end := range.all_after(':').int()
		passes := run_files(files[start..end])!
		println('${c_passes_prefix}${passes}')
		return
	}

	_ := build.w(name: 'w_for_errors_panic_tests') or { panic(err) }
	mut expected := 0
	for file in files {
		if os.file_name(file).starts_with('error_') {
			expected++
		}
	}
	// HACK: workaround V's immense internal memory leaks accumulating if run from same process... *sigh*
	exe := os.executable()
	mut passes := 0
	for start := 0; start < files.len; start += c_chunk_size {
		end := if start + c_chunk_size < files.len { start + c_chunk_size } else { files.len }
		os.setenv(c_range_env, '${start}:${end}', true)
		res := os.execute('"${exe}"')
		os.unsetenv(c_range_env)
		if res.exit_code != 0 {
			panic('[ERROR] error test files [${start}..${end}] failed:\n${res.output}')
		}
		for line in res.output.split_into_lines() {
			if line.starts_with(c_passes_prefix) {
				passes += line.all_after(c_passes_prefix).int()
				continue
			}
			eprintln(line)
		}
	}
	assert passes == expected
}
