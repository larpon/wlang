$test {
	backends: c, jit // TODO: too slow for the VM
	compare: false // the order of the output lines differs from run to run
}

$import async
$import mem
$import os
$import strings
$import w
$import w.ast
$import w.test.build
$import w.cat
$import w.errors
$import w.facts
$import w.lexer
$import w.parser
$import w.types

c_tests_root_path :: @code.dir

fn run_lexer(file string, a mem.Allocator) ![]w.WError {
	input := w.Input{
		source: file
		type:   .file
	}

	wtrace := w.make_trace(.run_time, 1)
	ts := types.new_types(a)
	f := facts.new_facts(ts, a)
	input_id := f.register_input(input)
	input_u8 := input.to(.buffer_u8, a)!

	$if @d.dump_source {
		eprintln('> test lexer errors source code:')
		input.dump(a)
	}

	l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace, allocator: a)
	l.lex_all()
	if l.errors.len == 0 {
		return error('expected errors, but lexing succeeded for "${file}"'@error)
	}
	w_errors := []w.WError{@allocator: a}
	for werr in l.errors {
		w_errors << w.WError{
			...werr
			text: errors.pretty(f, werr, false, a)
		}
	}
	return w_errors
}

fn run_parser(file string, a mem.Allocator) ![]w.WError {
	input := w.Input{
		source: file
		type:   .file
	}

	wtrace := w.make_trace(.run_time, 1)
	ts := types.new_types(a)
	f := facts.new_facts(ts, a)
	input_id := f.register_input(input)
	input_u8 := input.to(.buffer_u8, a)!

	$if @d.dump_source {
		eprintln('> test parser errors source code:')
		input.dump(a)
	}

	l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace, allocator: a)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		w_errors := ''
		for werr in l.errors {
			w_errors = '${w_errors}${errors.pretty(f, werr, false, a)}\n'@(a)
		}
		return error(w_errors.trim('\n', a))
	}
	code_ast := ast.new_ast(a)
	p := parser.make(
		wtrace:    wtrace
		tokens:    tokens
		code_ast:  code_ast
		types_reg: ts
		facts:     f
		allocator: a
	)

	// eprintln('parsing "${file}"...')
	p.parse()
	$if @d.dump_ast {
		eprintln('> test parser errors program AST:')
		code_ast.dump(ts)
	}

	parse_errors := []w.WError{@allocator: a}
	for werr in p.errors {
		parse_errors << werr
	}
	for werr in code_ast.errors {
		parse_errors << werr
	}
	if parse_errors.len == 0 {
		return error('expected errors, but lexing and parsing succeeded for "${file}"'@error)
	}

	w_errors := []w.WError{@allocator: a}
	for werr in parse_errors {
		w_errors << w.WError{
			...werr
			text: errors.pretty(f, werr, false, a)
		}
	}
	return w_errors
}

fn run_cat(file string, target_os string, a mem.Allocator) ![]w.WError {
	input := w.Input{
		source: file
		type:   .file
	}

	wtrace := w.make_trace(.run_time, 1)
	ts := types.new_types(a)
	f := facts.new_facts(ts, a)
	env := w.BuildEnv{
		defines: #[string]string{@allocator: a}
	}
	if target_os != '' {
		env.defines[w.c_target_os_define] = target_os
	}
	f.env = &env
	defer {
		// `env` dies with this frame
		f.env = nil
	}
	acat := cat.make(facts: f, wtrace: wtrace, types_reg: ts, allocator: a)

	input_id := f.register_input(input)
	input_u8 := input.to(.buffer_u8, a)!

	$if @d.dump_source {
		eprintln('> test cat errors source code:')
		input.dump(a)
	}

	l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace, allocator: a)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		w_errors := ''
		for werr in l.errors {
			w_errors = '${w_errors}${errors.pretty(f, werr, false, a)}\n'@(a)
		}
		return error(w_errors.trim('\n', a))
	}

	acat.pre_parse(include_builtin: true)!

	code_ast := ast.new_ast(a)
	p := parser.make(
		wtrace:    wtrace
		tokens:    tokens
		code_ast:  code_ast
		types_reg: ts
		facts:     f
		allocator: a
	)

	// eprintln('parsing "${file}"...')
	p.parse()
	$if @d.dump_ast {
		eprintln('> test cat errors parsed AST:')
		code_ast.dump(ts)
	}
	if p.errors.len > 0 {
		w_errors := ''
		for werr in p.errors {
			w_errors = '${w_errors}${errors.pretty(f, werr, false, a)}\n'@(a)
		}
		return error(w_errors.trim('\n', a))
	}

	acat.finalize(code_ast)

	$if @d.dump_program {
		eprintln('> test cat errors final ${code_ast.kind} AST:'@(a))
		code_ast.dump(ts)
	}

	if code_ast.errors.len == 0 {
		return error('expected errors, but lexing, parsing and cat succeeded for "${file}"'@error)
	}
	w_errors := []w.WError{@allocator: a}
	for werr in code_ast.errors {
		w_errors << w.WError{
			...werr
			text: errors.pretty(f, werr, false, a)
		}
	}
	return w_errors
}

// target_os_of returns the `-os` of the CAT error test `relative_path`, `<name>` of a `cat/os_<name>/` dir or `''`.
fn target_os_of(relative_path string, a mem.Allocator) string {
	if !relative_path.starts_with('cat/os_') {
		return ''
	}
	return relative_path.all_after('cat/os_', a).all_before('/', a)
}

struct PanicRun {
	backend string
	output  string
}

// run_panic runs `file` on each backend and returns the panic outputs.
fn run_panic(w_bin string, file string, a mem.Allocator) ![]PanicRun {
	runs := []PanicRun{@allocator: a}
	backends := []string{@allocator: a}
	backends << 'vm'
	backends << 'c'
	for backend in backends {
		res := os.execute('"${w_bin}" -b ${backend} run "${file}"'@(a), a)
		if res.exit_code == 0 {
			return error('expected `panic` for "${file}" on the ${backend} backend, but program exited with code 0'@error)
		}
		runs << PanicRun{
			backend: backend
			output:  res.output
		}
	}
	return runs
}

// error_texts returns the `text` of each of `errs`.
fn error_texts(errs []w.WError, a mem.Allocator) []string {
	texts := []string{@allocator: a}
	for werr in errs {
		texts << werr.text
	}
	return texts
}

// run_files runs the `error_` files of `files` and returns how many passed.
fn run_files(files []string, w_bin_for_testing_w_panics string) int {
	tests_root_path := c_tests_root_path

	pass_at := 95 // TODO: make these 100% when done with w.WError/w.Pos file index system
	last_match_percent := f32(0.0)
	passes := 0
	for file in files {
		arena := mem.make_arena(grow: true)
		defer {
			arena.free()
		}
		a := arena.allocator()
		if !os.file_name(file, a).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}

		expected_error_file := '${file.all_before_last('.w', a)}.txt'@(a)
		relative_path := file.all_after(tests_root_path, a).trim_left('/', a)
		expected_error := os.read_file(expected_error_file, a) or { panic(err.msg()) }
		if relative_path.starts_with('panic') {
			panic_runs := run_panic(w_bin_for_testing_w_panics, file, a) or {
				panic('[ERROR] expected panic: ${err.msg()}')
			}
			backends := []string{@allocator: a}
			for run in panic_runs {
				match_percent := strings.levenshtein_distance_percentage(run.output, expected_error)
				last_match_percent = match_percent
				if match_percent < pass_at {
					panic('[ERROR] expected panic output in "${relative_path}" on the ${run.backend} backend:\n${expected_error}\n---\nThe above did not match (${match_percent} < ${pass_at}) close enough to:\n${run.output}')
				}
				backends << run.backend
			}
			eprintln('[OK] the panic in file "${relative_path}" passed on ${backends.join(', ', a)}'@(a))
			passes++
		} else if relative_path.starts_with('cat') {
			cat_errors := run_cat(file, target_os_of(relative_path, a), a) or { panic('[ERROR] expected error: ${err.msg()}') }
			error_was_present := false
			for cat_error in cat_errors {
				error_text := cat_error.text
				match_percent := strings.levenshtein_distance_percentage(error_text, expected_error)
				last_match_percent = match_percent
				if match_percent >= pass_at {
					eprintln('[OK] the error in file "${relative_path}" passed at ${match_percent}'@(a))
					error_was_present = true
					passes++
					break
				}
			}
			if !error_was_present {
				list := error_texts(cat_errors, a).join('\n---\n', a)
				panic('[ERROR] expected cat error in "${relative_path}":\n${expected_error}\n---\nThe above was not found in, or did not match (${last_match_percent} < ${pass_at}) close enough to, any of:\n${list}')
			}
		} else if relative_path.starts_with('parser') {
			parse_errors := run_parser(file, a) or { panic('[ERROR] expected error: ${err.msg()}') }
			error_was_present := false
			for parse_error in parse_errors {
				error_text := parse_error.text
				match_percent := strings.levenshtein_distance_percentage(error_text, expected_error)
				last_match_percent = match_percent
				if match_percent >= pass_at {
					eprintln('[OK] the error in file "${relative_path}" passed at ${match_percent}'@(a))
					error_was_present = true
					passes++
					break
				}
			}
			if !error_was_present {
				list := error_texts(parse_errors, a).join('\n---\n', a)
				panic('[ERROR] expected parser error in "${relative_path}":\n${expected_error}\n---\nThe above was not found in, or did not match (${last_match_percent} < ${pass_at}) close enough to, any of:\n${list}')
			}
		} else if relative_path.starts_with('lexer') {
			lexer_errors := run_lexer(file, a) or { panic('[ERROR] expected error: ${err.msg()}') }
			error_was_present := false
			for lexer_error in lexer_errors {
				error_text := lexer_error.text
				match_percent := strings.levenshtein_distance_percentage(error_text, expected_error)
				last_match_percent = match_percent
				if match_percent >= pass_at {
					eprintln('[OK] the error in file "${relative_path}" passed at ${match_percent}'@(a))
					error_was_present = true
					passes++
					break
				}
			}
			if !error_was_present {
				list := error_texts(lexer_errors, a).join('\n---\n', a)
				panic('[ERROR] expected lexer error in "${relative_path}":\n${expected_error}\n---\nThe above was not found in, or did not match (${last_match_percent} < ${pass_at}) close enough to, any of:\n${list}')
			}
		} else {
			panic('[ERROR] expected test path "${relative_path}"')
		}
	}
	return passes
}

fn test_errors() ! {
	files := os.walk_ext(c_tests_root_path, '.w', allocator: context.temp_allocator)
	assert files.len > 0

	w_bin := build.w(name: 'w_for_errors_panic_tests', allocator: context.temp_allocator)!
	expected := 0
	for file in files {
		if os.file_name(file, context.temp_allocator).starts_with('error_') {
			expected++
		}
	}
	workers := if files.len < async.nr_cpus() { files.len } else { async.nr_cpus() }
	chunk := (files.len + workers - 1) / workers
	threads := []thread int{@allocator: context.temp_allocator}
	for i := 0; i < files.len; i += chunk {
		end := if i + chunk > files.len { files.len } else { i + chunk }
		threads << spawn run_files(files.slice_view(i, end), w_bin)
	}
	passes := 0
	for p in threads.wait() {
		passes += p
	}
	assert passes == expected
}
