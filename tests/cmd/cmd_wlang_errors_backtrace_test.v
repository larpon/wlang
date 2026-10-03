import os
import strings
import w.build

const c_backtrace_tests_path = os.real_path(os.join_path(@VMODROOT, 'tests', 'cmd', 'wlang',
	'errors_backtrace'))

fn test_cmd_errors_backtrace_output() {
	w_bin := build.w(name: 'w_for_cmd_backtrace_tests') or { panic(err) }

	w_files := os.walk_ext(c_backtrace_tests_path, '.w')
	assert w_files.len > 0, 'no .w test files found in ${c_backtrace_tests_path}'

	pass_at := 95.0
	mut errs := []string{}
	for w_file in w_files {
		expected_file := w_file.trim_right('.w') + '.txt'
		if !os.is_file(expected_file) {
			panic('${os.file_name(w_file)}: missing .txt file')
		}
		expected := os.read_file(expected_file) or {
			panic('${os.file_name(w_file)}: failed to read .txt file: ${err.msg()}')
		}

		cmd := '"${w_bin}" --backtrace run "${w_file}"'
		res := os.execute(cmd)
		if res.exit_code == 0 {
			panic('${os.file_name(w_file)}: expected non-zero exit code but got 0\n${res.output}')
		}

		actual := res.output
		match_percent := strings.levenshtein_distance_percentage(actual, expected)
		if match_percent >= pass_at {
			eprintln('[PASS] ${os.file_name(w_file)} passed at ${match_percent}')
		} else {
			errs << 'command: `${cmd}`:\n${os.file_name(w_file)}: did not match (${match_percent} < ${pass_at}):\n  expected: ${expected.trim_space()}\n  actual:   ${actual.trim_space()}'
		}
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} test(s) failed'
	}
}

fn test_cmd_errors_backtrace_c() {
	w_bin := build.w(name: 'w_for_cmd_backtrace_tests') or { panic(err) }
	for name, expected in {
		'assert_nested.w': 'FAIL: fn foo: assert false'
		'panic_in_fn.w':   'boom'
	} {
		res := os.execute('"${w_bin}" --backtrace -b c run "${os.join_path(c_backtrace_tests_path,
			name)}"')
		assert res.exit_code != 0
		assert res.output.contains(expected), res.output
		assert res.output.contains('wf_global_main_foo'), res.output
	}
}
