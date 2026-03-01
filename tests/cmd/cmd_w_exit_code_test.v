// vtest flaky: true
// vtest retry: 2
import os
import vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')
const c_exit_tests_path = os.join_path(os.real_path(@DIR), 'exit')

fn build_w() string {
	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'

	w_source := os.join_path(c_cmd_root_path, 'w.v')
	w_bin := os.join_path(os.vtmp_dir(), 'w')
	build_res := os.execute_or_panic('${v_exe} "${w_source}" -o "${w_bin}"')
	assert build_res.exit_code == 0, 'failed to build w: ${build_res.output}'
	assert os.is_executable(w_bin), 'w binary not found at ${w_bin}'

	return w_bin
}

struct ExitTest {
	file      string
	exit_code int
	output    string
}

fn test_cmd_exit_codes() {
	w_bin := build_w()

	tests := [
		ExitTest{
			file:      'exit_0.w'
			exit_code: 0
			output:    ''
		},
		ExitTest{
			file:      'exit_1.w'
			exit_code: 1
			output:    ''
		},
		ExitTest{
			file:      'exit_2.w'
			exit_code: 2
			output:    ''
		},
		ExitTest{
			file:      'exit_42.w'
			exit_code: 42
			output:    ''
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
		cmd := '"${w_bin}" "${w_file}"'
		res := os.execute(cmd)

		actual_lines := res.output.split_into_lines()
		filtered := actual_lines.filter(!it.starts_with('TODO: ')).join('\n')
		actual := if filtered != '' && res.output.ends_with('\n') {
			filtered + '\n'
		} else {
			filtered
		}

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
