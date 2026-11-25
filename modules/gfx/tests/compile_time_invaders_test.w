// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.exe
$import w.test.defines

c_invaders_example :: 'examples/gfx/compile_time_invaders.w'

fn test_invaders_fails_without_input() ! {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or { panic(err.msg()) }
	root :: os.real_path(os.dir(@w.modules, a), a)
	example :: os.join_path(root, c_invaders_example, a)
	flags :: defines.faster_exits(c_invaders_example, as_d_flags: true, allocator: a)
	if defines.is_virtual_windows() {
		assert flags.contains('gfx_window=virtual'), '`${c_invaders_example}` has no `gfx_window=virtual` in `defines.c_faster_exits`'
	}

	res := os.execute('"${w_bin}" ${flags} -b vm run "${example}"'@(a), a)
	assert res.exit_code != 0, 'expected non-zero exit from `\$error` after 0 kills, but got exit 0:\n${res.output}'
	assert res.output.contains('MISSION FAILED'), 'expected "MISSION FAILED" in output, but got:\n${res.output}'
	eprintln('[OK] invaders compile-time example failed as expected with 0 kills')
}
