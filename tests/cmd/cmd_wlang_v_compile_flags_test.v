import os
import w.build
import w.util

const c_programs_path = os.real_path(os.join_path(@VMODROOT, 'tests', 'cmd', 'wlang',
	'programs'))

const c_parallel_test_main = os.join_path(os.real_path(@VMODROOT), 'tests', 'cat', 'parallel_test_1',
	'main.w')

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

fn run_programs(w_bin string) {
	mut jobs := []util.ShellJob{cap: c_non_trivial_programs.len}
	mut expecteds := []string{cap: c_non_trivial_programs.len}
	for prog in c_non_trivial_programs {
		w_file := os.join_path(c_programs_path, prog)
		expected_file := w_file.trim_right('.w') + '.txt'
		expecteds << os.read_file(expected_file) or {
			panic('${prog}: failed to read .txt file: ${err.msg()}')
		}
		jobs << util.ShellJob{
			cmd: ['"${w_bin}"', 'run', '"${w_file}"']
		}
	}
	results := util.run_jobs(jobs, collect: true) or { panic(err.msg()) }

	mut errs := []string{}
	for i, job_res in results {
		prog := c_non_trivial_programs[i]
		expected := expecteds[i]
		if job_res.result.exit_code != 0 {
			errs << '${prog}: exit code ${job_res.result.exit_code}\n${job_res.result.output}'
			continue
		}
		if job_res.result.output != expected {
			errs << '${prog}:\n  expected: ${expected.trim_space()}\n  actual:   ${job_res.result.output.trim_space()}'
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

fn run_parallel_test_1(w_bin string) {
	cmd := '"${w_bin}" run "${c_parallel_test_main}"'
	res := os.execute(cmd)
	assert res.exit_code == 0, 'parallel_test_1/main.w: exit code ${res.exit_code}\n${res.output}'
	eprintln('[OK] parallel_test_1/main.w')
}

fn test_w_v_compiles_with_prod_and_runs_complex_programs() {
	w_bin := build.w(name: 'w_prod_test', vflags: ['-parallel-cc', '-prod']) or { panic(err) }
	eprintln('[OK] cmd/wlang.v compiled with -prod')
	run_programs(w_bin)
	run_parallel_test_1(w_bin)
}

fn test_w_v_compiles_with_no_parallel_and_runs_complex_programs() {
	w_bin := build.w(name: 'w_no_parallel_test', vflags: ['-d', 'no_parallel']) or { panic(err) }
	eprintln('[OK] cmd/wlang.v compiled with -d no_parallel')
	run_programs(w_bin)
	run_parallel_test_1(w_bin)
}
