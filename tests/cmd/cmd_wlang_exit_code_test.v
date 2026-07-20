import os
import w.build

const c_exit_tests_path = os.real_path(os.join_path(@VMODROOT, 'tests', 'cmd', 'exit'))

struct ExitTest {
	file      string
	exit_code int
	output    string
}

fn test_cmd_exit_codes() {
	w_bin := build.w(name: 'w_for_cmd_exit_tests') or { panic(err) }

	tests := [
		ExitTest{
			file:      'exit_0.w'
			exit_code: 0
		},
		ExitTest{
			file:      'exit_1.w'
			exit_code: 1
		},
		ExitTest{
			file:      'exit_2.w'
			exit_code: 2
		},
		ExitTest{
			file:      'exit_42.w'
			exit_code: 42
		},
		ExitTest{
			file:      'exit_print_then_exit.w'
			exit_code: 3
			output:    'before exit\n'
		},
	]

	mut errs := []string{}
	for t in tests {
		w_file := os.join_path(c_exit_tests_path, t.file)
		cmd := '"${w_bin}" run "${w_file}"'
		res := os.execute(cmd)

		actual := res.output

		if res.exit_code != t.exit_code {
			errs << '${t.file}: expected exit code ${t.exit_code}, got ${res.exit_code}\n  output: ${actual.trim_space()}'
			continue
		}
		if actual != t.output {
			errs << '${t.file}: expected output ${t.output.trim_space()}, got ${actual.trim_space()}'
			continue
		}
		eprintln('[OK] ${t.file} (exit ${t.exit_code})')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} exit code test(s) failed'
	}
}
