// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.exe

// NOTE: these are explicit instead of trawling the dir, to allow for WIP/experimental commands to live there also
c_commands_tested :: [2]string{'wlang', 'export'}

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
