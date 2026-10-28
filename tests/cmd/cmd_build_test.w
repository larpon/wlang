// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.exe

// NOTE: these are explicit instead of trawling the dir, to allow for WIP/experimental commands to live there also
c_commands_tested :: [2]string{'wlang', 'export'}
c_tools_tested :: [4]string{'gen_w', 'git_pre_commit_hook', 'raspberry_pi_bootstrap', 'wseed'}

fn test_commands_in_cmd_dir_build_and_run() {
	a := context.temp_allocator
	cmd_root_path := os.join_path(os.dir(@w.modules, a), 'cmd', a)
	w_exe := exe.w(allocator: a) or { panic(err.msg()) }

	tmp_dir := os.w_tmp_dir(a)
	backend := $if @backend.c { 'c' } $else { 'vm' }
	for _, cmd_name in c_commands_tested {
		w_file := os.join_path(cmd_root_path, '${cmd_name}.w'@(a), a)
		// NOTE: PID and backend to keep parallel runs separate
		cmd := os.join_path(tmp_dir, 'w_cmd_build_test_${cmd_name}_${backend}_${os.getpid()}'@(a), a)
		res := os.execute('"${w_exe}" -b c -o "${cmd}" "${w_file}"'@(a), a)
		assert res.exit_code == 0, 'building ${w_file} failed:\n${res.output}'
		assert os.is_file(cmd, a)
		help_res := os.execute('"${cmd}" -h'@(a), a)
		assert help_res.exit_code == 0, '`${cmd} -h` failed:\n${help_res.output}'
		os.rm(cmd, a) or { panic('rm failed: ${err.msg()}') }
	}
}

// test_tools_in_cmd_tools_dir_build checks that the tools in `cmd/tools` build (some run git, so they are not run).
fn test_tools_in_cmd_tools_dir_build() {
	a := context.temp_allocator
	tools_path := os.join_path(os.dir(@w.modules, a), 'cmd', 'tools', a)
	w_exe := exe.w(allocator: a) or { panic(err.msg()) }

	tmp_dir := os.w_tmp_dir(a)
	backend := $if @backend.c { 'c' } $else { 'vm' }
	for _, tool_name in c_tools_tested {
		w_file := os.join_path(tools_path, '${tool_name}.w'@(a), a)
		// NOTE: PID and backend to keep parallel runs separate
		tool := os.join_path(tmp_dir, 'w_cmd_build_test_${tool_name}_${backend}_${os.getpid()}'@(a), a)
		res := os.execute('"${w_exe}" -b c -o "${tool}" "${w_file}"'@(a), a)
		assert res.exit_code == 0, 'building ${w_file} failed:\n${res.output}'
		assert os.is_file(tool, a)
		os.rm(tool, a) or { panic('rm failed: ${err.msg()}') }
	}
}

// test_gen_w_output_runs checks that the program `cmd/tools/gen_w.w` generates compiles and runs.
fn test_gen_w_output_runs() {
	a := context.temp_allocator
	w_exe := exe.w(allocator: a) or { panic(err.msg()) }
	gen_w := os.join_path(os.dir(@w.modules, a), 'cmd', 'tools', 'gen_w.w', a)
	backend := $if @backend.c { 'c' } $else { 'vm' }
	// NOTE: PID and backend to keep parallel runs separate
	out := os.join_path(os.w_tmp_dir(a), 'w_cmd_build_test_gen_w_output_${backend}_${os.getpid()}.w'@(a), a)
	gen_res := os.execute('"${w_exe}" run "${gen_w}" --out="${out}"'@(a), a)
	assert gen_res.exit_code == 0, 'running ${gen_w} failed:\n${gen_res.output}'
	run_res := os.execute('"${w_exe}" -b c run "${out}"'@(a), a)
	assert run_res.exit_code == 0, 'the generated ${out} failed:\n${run_res.output}'
	os.rm(out, a) or { panic('rm failed: ${err.msg()}') }
}
