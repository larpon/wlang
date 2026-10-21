import os
import runtime
import strings
import w.build

const c_error_tests_path = os.real_path(os.join_path(@VMODROOT, 'tests', 'cmd', 'wlang',
	'errors'))

const c_pass_at = 95.0

fn run_error_files(w_files []string, w_bin string) []string {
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
		if res.exit_code == 0 {
			panic('${os.file_name(w_file)}: expected non-zero exit code but got 0\n${res.output}')
		}

		actual := res.output
		match_percent := strings.levenshtein_distance_percentage(actual, expected)
		if match_percent >= c_pass_at {
			eprintln('[PASS] ${os.file_name(w_file)} passed at ${match_percent}')
		} else {
			errs << 'command: `${cmd}`:\n${os.file_name(w_file)}: did not match (${match_percent} < ${c_pass_at}):\n  expected: ${expected.trim_space()}\n  actual:   ${actual.trim_space()}'
		}
	}
	return errs
}

fn test_cmd_error_output() {
	w_bin := build.w(name: 'w_for_cmd_error_output_tests') or { panic(err) }

	// `test_modules/` contains modules some tests import
	w_files := os.walk_ext(c_error_tests_path, '.w').filter(!it.contains('/test_modules/'))
	assert w_files.len > 0, 'no .w test files found in ${c_error_tests_path}'

	workers := if w_files.len < runtime.nr_cpus() { w_files.len } else { runtime.nr_cpus() }
	chunk := (w_files.len + workers - 1) / workers
	mut threads := []thread []string{}
	for i := 0; i < w_files.len; i += chunk {
		end := if i + chunk > w_files.len { w_files.len } else { i + chunk }
		threads << spawn run_error_files(w_files[i..end], w_bin)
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
