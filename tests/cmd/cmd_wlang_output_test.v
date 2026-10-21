import os
import runtime
import w.build

const c_tests_path = os.real_path(os.join_path(@VMODROOT, 'tests', 'cmd', 'wlang'))
const c_tests_cmd_path = os.real_path(os.join_path(@VMODROOT, 'tests', 'cmd'))

fn test_no_stray_w_files_in_cmd_root() {
	cmd_dir := c_tests_cmd_path
	// `_test.w` files are test runners, not programs
	stray := (os.ls(cmd_dir) or { panic(err) }).filter(it.ends_with('.w')
		&& !it.ends_with('_test.w') && os.is_file(os.join_path(cmd_dir, it)))
	assert stray.len == 0, 'stray .w file(s) directly in "tests/cmd/". Move them into tests/cmd/wlang/: ${stray}'
}

fn run_output_files(w_files []string, w_bin string) []string {
	mut errs := []string{}
	for w_file in w_files {
		expected_file := w_file.trim_right('.w') + '.txt'
		if !os.is_file(expected_file) {
			panic('${os.file_name(w_file)}: missing .txt file')
		}
		expected := os.read_file(expected_file) or {
			panic('${os.file_name(w_file)}: failed to read .txt file: ${err.msg()}')
		}

		cmd := '"${w_bin}" run "${w_file}"'
		res := os.execute(cmd)
		if res.exit_code != 0 {
			panic('${os.file_name(w_file)}: exit code ${res.exit_code}\n${res.output}')
		}

		actual := res.output
		if actual != expected {
			errs << 'command: `${cmd}`:\n${os.file_name(w_file)}:\n  expected: ${expected.trim_space()}\n  actual:   ${actual.trim_space()}'
			continue
		}
		eprintln('[OK] ${os.file_name(w_file)}')
	}
	return errs
}

fn test_cmd_output() {
	w_bin := build.w(name: 'w_for_cmd_output_tests') or { panic(err) }

	errors_path := os.join_path(c_tests_path, 'errors')
	errors_backtrace_path := os.join_path(c_tests_path, 'errors_backtrace')
	// `defines/` tests need specific `-d` flags to run, see `cmd_wlang_defines_test.v`.
	defines_path := os.join_path(c_tests_path, 'defines')
	w_files := os.walk_ext(c_tests_path, '.w').filter(!it.starts_with(errors_path)
		&& !it.starts_with(errors_backtrace_path) && !it.starts_with(defines_path))
	assert w_files.len > 0, 'no .w test files found in ${c_tests_path}'

	workers := if w_files.len < runtime.nr_cpus() { w_files.len } else { runtime.nr_cpus() }
	chunk := (w_files.len + workers - 1) / workers
	mut threads := []thread []string{}
	for i := 0; i < w_files.len; i += chunk {
		end := if i + chunk > w_files.len { w_files.len } else { i + chunk }
		threads << spawn run_output_files(w_files[i..end], w_bin)
	}
	mut errs := []string{}
	for result in threads.wait() {
		errs << result
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} test(s) failed'
	}
}
