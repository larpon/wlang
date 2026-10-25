$import os
$import strings
$import w.build

c_backtrace_tests_path :: '${@code.dir}/wlang/errors_backtrace'

fn test_cmd_errors_backtrace_output() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_cmd_backtrace_tests', allocator: a) or { panic(err.msg()) }

	w_files := os.walk_ext(c_backtrace_tests_path, '.w', allocator: a)
	assert w_files.len > 0, 'no .w test files found in ${c_backtrace_tests_path}'

	pass_at := f32(95.0)
	errs := []string{@allocator: a}
	for _, w_file in w_files {
		expected_file := '${w_file.trim_right('.w', a)}.txt'@(a)
		if !os.is_file(expected_file, a) {
			panic('${os.file_name(w_file, a)}: missing .txt file')
		}
		expected := os.read_file(expected_file, a) or {
			panic('${os.file_name(w_file, a)}: failed to read .txt file: ${err.msg()}')
		}

		cmd := '"${w_bin}" -backtrace run "${w_file}"'@(a)
		res := os.execute(cmd, a)
		if res.exit_code == 0 {
			panic('${os.file_name(w_file, a)}: expected non-zero exit code but got 0\n${res.output}')
		}

		actual := res.output
		match_percent := strings.levenshtein_distance_percentage(actual, expected)
		if match_percent >= pass_at {
			eprintln('[PASS] ${os.file_name(w_file, a)} passed at ${match_percent}'@(a))
		} else {
			errs << 'command: `${cmd}`:\n${os.file_name(w_file, a)}: did not match (${match_percent} < ${pass_at}):\n  expected: ${expected.trim_space(a)}\n  actual:   ${actual.trim_space(a)}'@(a)
		}
	}

	if errs.len > 0 {
		for _, e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} test(s) failed'
	}
}

fn test_cmd_errors_backtrace_c() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_cmd_backtrace_tests', allocator: a) or { panic(err.msg()) }
	for name, expected in #{
		'assert_nested.w': 'FAIL: fn foo: assert false'
		'panic_in_fn.w': 'boom'
	} {
		res := os.execute('"${w_bin}" -backtrace -b c run "${os.join_path(c_backtrace_tests_path, name, a)}"'@(a), a)
		assert res.exit_code != 0
		assert res.output.contains(expected), res.output
		assert res.output.contains('wf_global_main_foo'), res.output
	}
}
