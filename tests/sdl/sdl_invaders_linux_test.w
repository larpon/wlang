// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	os: linux
}

$import os
$import w.exe

c_invaders_example :: '${@code.dir}/../../examples/sdl/sdl_compile_time_invaders.w'

fn test_sdl_invaders_fails_without_input() ! {
	a := context.temp_allocator
	test.require_display()!

	w_bin :: exe.w(allocator: a) or { panic(err.msg()) }

	res := os.execute('"${w_bin}" -d timeout=0.5 -d result_splash=0.1 run "${c_invaders_example}"'@(a), a)
	assert res.exit_code != 0, 'expected non-zero exit from `\$error` after 0 kills, but got exit 0:\n${res.output}'
	assert res.output.contains('MISSION FAILED'), 'expected "MISSION FAILED" in output, but got:\n${res.output}'
	eprintln('[OK] sdl invaders compile-time example failed as expected with 0 kills')
}
