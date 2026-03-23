// vtest flaky: true
// vtest retry: 2
import os
import vxt

const c_cmd_root_path = os.join_path(os.real_path(@VMODROOT), 'cmd')
const c_programs_path = os.join_path(os.real_path(@DIR), 'w', 'programs')

const c_non_trivial_programs = [
	'fibonacci.w',
	'struct_method.w',
	'struct_init_default_values.w',
	'compile_time_run_decl.w',
	'compile_time_run_const.w',
	'context_propagation.w',
	'context_push.w',
	'context_method.w',
]

fn test_w_v_compiles_with_prod_and_runs_complex_programs() {
	v_exe := vxt.vexe()
	assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'

	w_source := os.join_path(c_cmd_root_path, 'w.v')
	w_bin := os.join_path(os.vtmp_dir(), 'w_prod_test')
	build_res := os.execute('${v_exe} -parallel-cc -prod "${w_source}" -o "${w_bin}"')
	assert build_res.exit_code == 0, 'failed to build w with -prod:\n${build_res.output}'
	assert os.is_executable(w_bin), 'w binary not found at ${w_bin}'
	eprintln('[OK] cmd/w.v compiled with -prod')

	mut errs := []string{}
	for prog in c_non_trivial_programs {
		w_file := os.join_path(c_programs_path, prog)
		expected_file := w_file.trim_right('.w') + '.txt'
		expected := os.read_file(expected_file) or {
			panic('${prog}: failed to read .txt file: ${err.msg()}')
		}

		cmd := '"${w_bin}" "${w_file}"'
		res := os.execute(cmd)
		if res.exit_code != 0 {
			errs << '${prog}: exit code ${res.exit_code}\n${res.output}'
			continue
		}

		if res.output != expected {
			errs << '${prog}:\n  expected: ${expected.trim_space()}\n  actual:   ${res.output.trim_space()}'
			continue
		}
		eprintln('[OK] ${prog}')
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		assert false, '${errs.len} program(s) failed with prod-compiled w'
	}
}
