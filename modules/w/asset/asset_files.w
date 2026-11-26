// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os

// read_bytes returns the contents of `path` in an `assets` dir next to the executable or in the current dir.
pub fn read_bytes(path string, a mem.Allocator) ![]u8 {
	ta :: context.temp_allocator
	exe_dir :: os.dir(os.executable(ta), ta)
	next_to_exe :: os.join_path(exe_dir, 'assets', path, ta)
	if os.is_file(next_to_exe, ta) {
		return os.read_bytes(next_to_exe, a)
	}
	in_work_dir :: os.join_path(os.getwd(ta), 'assets', path, ta)
	if os.is_file(in_work_dir, ta) {
		return os.read_bytes(in_work_dir, a)
	}
	return error('asset: `${path}` is not in `${exe_dir}/assets` or `./assets`'@error)
}
