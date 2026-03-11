import os
import strings
import vxt

const c_backtrace_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')
const c_backtrace_tests_path = os.join_path(os.real_path(@DIR), 'w', 'errors_backtrace')

fn build_w_for_backtrace_tests() string {
	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'

	w_source := os.join_path(c_backtrace_cmd_root_path, 'w.v')
	w_bin := os.join_path(os.vtmp_dir(), 'w_for_cmd_backtrace_tests')
	build_res := os.execute_or_panic('${v_exe} "${w_source}" -o "${w_bin}"')
	assert build_res.exit_code == 0, 'failed to build w: ${build_res.output}'
	assert os.is_executable(w_bin), 'w binary not found at ${w_bin}'

	return w_bin
}

fn test_cmd_errors_backtrace_output() {
	w_bin := build_w_for_backtrace_tests()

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

		cmd := '"${w_bin}" --backtrace "${w_file}"'
		res := os.execute(cmd)
		if res.exit_code == 0 {
			panic('${os.file_name(w_file)}: expected non-zero exit code but got 0\n${res.output}')
		}

		actual_lines := res.output.split_into_lines()
		filtered := actual_lines.filter(!it.starts_with('TODO: ')).join('\n')
		actual := if res.output.ends_with('\n') { filtered + '\n' } else { filtered }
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
