import os
import vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')
const c_tests_path = os.join_path(os.real_path(@DIR), 'w')

fn build_w() string {
	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'

	w_source := os.join_path(c_cmd_root_path, 'w.v')
	w_bin := os.join_path(os.vtmp_dir(), 'w_for_cmd_output_tests')
	build_res := os.execute_or_panic('${v_exe} "${w_source}" -o "${w_bin}"')
	assert build_res.exit_code == 0, 'failed to build w: ${build_res.output}'
	assert os.is_executable(w_bin), 'w binary not found at ${w_bin}'

	return w_bin
}

fn test_cmd_output() {
	w_bin := build_w()

	errors_path := os.join_path(c_tests_path, 'errors')
	errors_backtrace_path := os.join_path(c_tests_path, 'errors_backtrace')
	w_files := os.walk_ext(c_tests_path, '.w').filter(!it.starts_with(errors_path)
		&& !it.starts_with(errors_backtrace_path))
	assert w_files.len > 0, 'no .w test files found in ${c_tests_path}'

	mut errs := []string{}
	for w_file in w_files {
		expected_file := w_file.trim_right('.w') + '.txt'
		if !os.is_file(expected_file) {
			panic('${os.file_name(w_file)}: missing .txt file')
		}
		expected := os.read_file(expected_file) or {
			panic('${os.file_name(w_file)}: failed to read .txt file: ${err.msg()}')
		}

		cmd := '"${w_bin}" "${w_file}"'
		res := os.execute(cmd)
		if res.exit_code != 0 {
			panic('${os.file_name(w_file)}: exit code ${res.exit_code}\n${res.output}')
		}

		// TODO: strip "TODO: " lines from actual output before comparing.
		// The parser emits eprintln("TODO: ...") messages on stderr (captured here via
		// os.execute) for known work-in-progress paths, e.g. when a module body calls
		// a function from another module (as in builtin.alloc/dealloc calling mem.malloc).
		// Remove this filter once the parser's dependency-solver handles module member
		// expressions in function bodies properly.
		actual_lines := res.output.split_into_lines()
		filtered := actual_lines.filter(!it.starts_with('TODO: ')).join('\n')
		actual := if res.output.ends_with('\n') { filtered + '\n' } else { filtered }
		if actual != expected {
			errs << 'command: `${cmd}`:\n${os.file_name(w_file)}:\n  expected: ${expected.trim_space()}\n  actual:   ${actual.trim_space()}'
			continue
		}
		eprintln('[OK] ${os.file_name(w_file)}')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} test(s) failed'
	}
}
