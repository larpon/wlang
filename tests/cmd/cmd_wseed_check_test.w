// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // builds seed C sources + three compilers - no need to run all that twice...
}

$import os
$import w.exe

fn wseed_check(seed_dir string) os.Result {
	a := context.temp_allocator
	w_exe := exe.w(allocator: a) or { panic(err.msg()) }
	root := os.dir(@w.modules, a)
	return os.execute('cd "${root}" && "${w_exe}" run cmd/tools/wseed.w -check -o "${seed_dir}"'@(a), a)
}

// test_seeds_bootstrap_current_source fails if seed C sources in `seed/` must/should be refreshed.
// host seed C source should be able to bootstrap current source (including uncommitted changes) and for now
// all seed C sources must also be from same W commit.
fn test_seeds_bootstrap_current_source() {
	res := wseed_check('seed')
	assert res.exit_code == 0, res.output
}

fn test_check_fails_for_seeds_of_different_commits() {
	a := context.temp_allocator
	// NOTE: PID to keep parallel runs separate
	dir := os.join_path(os.w_tmp_dir(a), 'w_wseed_check_test_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.write_file(os.join_path(dir, 'wlang_linux_amd64.c', a), '\twg_g_main_version_info = W_STR("wlang v0.0.1 aaaaaaaa", 22);\n', a) or { panic(err.msg()) }
	os.write_file(os.join_path(dir, 'wlang_linux_arm32.c', a), '\twg_g_main_version_info = W_STR("wlang v0.0.1 bbbbbbbb", 22);\n', a) or { panic(err.msg()) }
	res := wseed_check(dir)
	assert res.exit_code == 1, res.output
	assert res.output.contains('seed C sources are generated from different W commits'), res.output
	assert res.output.contains('wlang_linux_arm32.c: bbbbbbbb'), res.output
}

fn test_check_fails_without_seed_dir() {
	a := context.temp_allocator
	dir := os.join_path(os.w_tmp_dir(a), 'w_wseed_check_test_missing_${os.getpid()}'@(a), a)
	res := wseed_check(dir)
	assert res.exit_code == 1, res.output
	assert res.output.contains('directory is missing, run `make`/`make.bat` and try this test again'), res.output
}

fn test_check_fails_for_seed_without_version_info() {
	a := context.temp_allocator
	// NOTE: PID to keep parallel runs separate
	dir := os.join_path(os.w_tmp_dir(a), 'w_wseed_check_test_no_version_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.write_file(os.join_path(dir, 'wlang_linux_amd64.c', a), '\tother_version_info = W_STR("wlang v0.0.1 aaaaaaaa", 22);\n', a) or {
		panic(err.msg())
	}
	res := wseed_check(dir)
	assert res.exit_code == 1, res.output
	assert res.output.contains('has no `wg_g_main_version_info = W_STR("wlang v`'), res.output
}

fn test_check_fails_if_seed_compiler_can_not_build_for_a_target() {
	a := context.temp_allocator
	root := os.dir(@w.modules, a)
	seed_dir := os.join_path(root, 'seed', a)
	// NOTE: PID to keep parallel runs separate
	dir := os.join_path(os.w_tmp_dir(a), 'w_wseed_check_test_target_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	marker := ''
	for _, file in os.ls(seed_dir, a) or { panic(err.msg()) } {
		if file.starts_with('wlang_') && file.ends_with('.c') {
			src := os.read_file(os.join_path(seed_dir, file, a), a) or { panic(err.msg()) }
			start := src.last_index('wg_g_main_version_info = W_STR(') or { panic('${file} has no version_info') }
			marker = src.substr(start, int(src.len), a).all_before('\n', a)
			os.write_file(os.join_path(dir, file, a), src, a) or { panic(err.msg()) }
		}
	}
	os.write_file(os.join_path(dir, 'wlang_bogus_amd64.c', a), '\t${marker}\n'@(a), a) or { panic(err.msg()) }
	res := wseed_check(dir)
	assert res.exit_code == 1, res.output
	assert res.output.contains('can not build current source for `-os bogus -arch amd64`'), res.output
}
