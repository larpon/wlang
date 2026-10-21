$test {
	compare: false // `[OK]` lines comes out unordered due to threading, output from *pair* .w/.txt files *is checked*
}

$import os
$import runtime
$import strings
$import w.build

c_error_tests_path :: '${@code.dir}/wlang/errors'

c_pass_at :: 95.0

fn run_error_files(w_files []string, w_bin string) []string {
	a := context.temp_allocator
	errs := []string{@allocator: a}
	for _, w_file in w_files {
		expected_file := '${w_file.all_before_last('.w', a)}.txt'@(a)
		if !os.is_file(expected_file, a) {
			panic('${os.file_name(w_file, a)}: missing .txt file')
		}
		expected := os.read_file(expected_file, a) or {
			panic('${os.file_name(w_file, a)}: failed to read .txt file: ${err.msg()}')
		}

		// TODO: run on C backend too
		cmd := '"${w_bin}" run "${w_file}"'@(a)
		res := os.execute(cmd, a)
		if res.exit_code == 0 {
			panic('${os.file_name(w_file, a)}: expected non-zero exit code but got 0\n${res.output}')
		}

		actual := res.output
		match_percent := strings.levenshtein_distance_percentage(actual, expected)
		if match_percent >= c_pass_at {
			eprintln('[OK] ${os.file_name(w_file, a)} passed at ${match_percent}'@(a))
		} else {
			errs << 'command: `${cmd}`:\n${os.file_name(w_file, a)}: did not match (${match_percent} < ${c_pass_at}):\n  expected: ${expected.trim_space(a)}\n  actual:   ${actual.trim_space(a)}'@(a)
		}
	}
	return errs
}

fn test_cmd_error_output() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_cmd_error_output_tests', allocator: a) or { panic(err.msg()) }

	// `test_modules/` holds the modules the tests import.
	w_files := []string{@allocator: a}
	for _, f in os.walk_ext(c_error_tests_path, '.w', allocator: a) {
		if !f.contains('/test_modules/') {
			w_files << f
		}
	}
	assert w_files.len > 0, 'no .w test files found in ${c_error_tests_path}'

	workers := if w_files.len < runtime.nr_cpus() { w_files.len } else { runtime.nr_cpus() }
	chunk := (w_files.len + workers - 1) / workers
	threads := []thread []string{@allocator: a}
	for i := 0; i < w_files.len; i += chunk {
		end := if i + chunk > w_files.len { w_files.len } else { i + chunk }
		threads << spawn run_error_files(w_files.slice_view(i, end), w_bin)
	}
	errs := []string{@allocator: a}
	for _, result in threads.wait() {
		for _, e in result {
			errs << e
		}
	}

	if errs.len > 0 {
		for _, e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} test(s) failed'
	}
}
