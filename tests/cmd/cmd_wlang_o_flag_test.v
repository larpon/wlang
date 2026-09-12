// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w.build

const work_dir = os.join_path(os.vtmp_dir(), 'w_o_flag_test_${os.getpid()}')

fn testsuite_begin() {
	os.mkdir_all(work_dir) or { panic(err) }
}

fn testsuite_end() {
	os.rmdir_all(work_dir) or {}
}

fn write_prog(name string) string {
	prog := os.join_path(work_dir, name)
	os.write_file(prog, 'fn main() {\n\tprintln("hi from -o")\n}\n') or { panic(err) }
	return prog
}

fn test_o_c_source_implies_c_backend() {
	w_bin := build.w(name: 'w_o_flag_test') or { panic(err) }
	prog := write_prog('c_src.w')
	out := os.join_path(work_dir, 'c_src.c')

	res := os.execute('${w_bin} -o ${out} ${prog}')
	assert res.exit_code == 0, 'expected success for -o ${out}, got:\n${res.output}'
	assert os.is_file(out), 'expected C source at ${out}'
	source := os.read_file(out) or { panic(err) }
	assert source.contains('#include'), 'expected C source, got:\n${source[..100]}'

	res_run := os.execute('${w_bin} -o ${out} run ${prog}')
	assert res_run.exit_code != 0, 'expected failure for -o *.c together with run'
}

fn test_o_c_backend_executable() {
	w_bin := build.w(name: 'w_o_flag_test') or { panic(err) }
	prog := write_prog('exe.w')
	out := os.join_path(work_dir, 'exe')

	res := os.execute('${w_bin} -b c -o ${out} ${prog}')
	assert res.exit_code == 0, 'expected success for -b c -o ${out}, got:\n${res.output}'
	assert os.is_executable(out), 'expected executable at ${out}'
	exe_res := os.execute(out)
	assert exe_res.exit_code == 0, 'built executable failed:\n${exe_res.output}'
	assert exe_res.output.contains('hi from -o'), 'unexpected output:\n${exe_res.output}'

	out_run := os.join_path(work_dir, 'exe_run')
	res_run := os.execute('${w_bin} -b c -o ${out_run} run ${prog}')
	assert res_run.exit_code == 0, 'expected success, got:\n${res_run.output}'
	assert res_run.output.contains('hi from -o'), 'unexpected output:\n${res_run.output}'
	assert os.is_executable(out_run), 'expected executable to be kept at ${out_run}'
}

fn test_o_vm_backend_bytecode() {
	w_bin := build.w(name: 'w_o_flag_test') or { panic(err) }
	prog := write_prog('bc.w')

	out_bare := os.join_path(work_dir, 'bc_bare')
	res_bare := os.execute('${w_bin} -o ${out_bare} ${prog}')
	assert res_bare.exit_code == 0, 'expected success, got:\n${res_bare.output}'
	assert os.is_executable(out_bare), 'expected an executable at ${out_bare}'
	bare_res := os.execute(out_bare)
	assert bare_res.output.contains('hi from -o'), 'unexpected output:\n${bare_res.output}'

	out_wbc := os.join_path(work_dir, 'bc_explicit.wbc')
	res_wbc := os.execute('${w_bin} -o ${out_wbc} ${prog}')
	assert res_wbc.exit_code == 0, 'expected success, got:\n${res_wbc.output}'
	assert os.is_file(out_wbc), 'expected bytecode at ${out_wbc}'
	load_res := os.execute('${w_bin} --load-bc=${out_wbc}')
	assert load_res.exit_code == 0, 'load-bc failed:\n${load_res.output}'
	assert load_res.output.contains('hi from -o'), 'unexpected output:\n${load_res.output}'

	out_run := os.join_path(work_dir, 'bc_run.wbc')
	res_run := os.execute('${w_bin} -o ${out_run} run ${prog}')
	assert res_run.exit_code == 0, 'expected success, got:\n${res_run.output}'
	assert res_run.output.contains('hi from -o'), 'unexpected output:\n${res_run.output}'
	assert os.is_file(out_run), 'expected bytecode to be kept at ${out_run}'
}

fn test_o_directory_infers_name() {
	w_bin := build.w(name: 'w_o_flag_test') or { panic(err) }
	prog := write_prog('dir_infer.w')
	out_dir := os.join_path(work_dir, 'outdir')
	os.mkdir_all(out_dir) or { panic(err) }

	res_bc := os.execute('${w_bin} -o ${out_dir} ${prog}')
	assert res_bc.exit_code == 0, 'expected success, got:\n${res_bc.output}'
	assert os.is_executable(os.join_path(out_dir, 'dir_infer')), 'expected an executable at ${out_dir}/dir_infer'

	res_exe := os.execute('${w_bin} -b c -o ${out_dir}${os.path_separator} run ${prog}')
	assert res_exe.exit_code == 0, 'expected success, got:\n${res_exe.output}'
	assert res_exe.output.contains('hi from -o'), 'unexpected output:\n${res_exe.output}'
	assert os.is_executable(os.join_path(out_dir, 'dir_infer')), 'expected executable at ${out_dir}/dir_infer'

	missing := os.join_path(work_dir, 'no_such_dir') + os.path_separator
	res_missing := os.execute('${w_bin} -o ${missing} ${prog}')
	assert res_missing.exit_code != 0, 'expected failure for a missing output directory'
	assert res_missing.output.contains('does not exist'), 'unexpected error:\n${res_missing.output}'
}

fn test_o_flag_conflicts() {
	w_bin := build.w(name: 'w_o_flag_test') or { panic(err) }
	prog := write_prog('conflict.w')
	out := os.join_path(work_dir, 'conflict.wbc')

	res := os.execute('${w_bin} -o ${out} --save-bc=${out} ${prog}')
	assert res.exit_code == 64, 'expected usage error for -o with --save-bc, got:\n${res.output}'

	res_no_input := os.execute('${w_bin} -o ${out}')
	assert res_no_input.exit_code == 64, 'expected usage error for -o without input, got:\n${res_no_input.output}'
}
