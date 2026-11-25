// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os
$import w.exe
$import w.util.jobs

c_window_virtual_testdata :: '${@code.dir}/testdata/window_virtual.w'
c_window_virtual_displays_testdata :: '${@code.dir}/testdata/window_virtual_displays.w'
c_window_virtual_invalid_testdata :: '${@code.dir}/testdata/window_virtual_invalid.w'
c_invalid_virtual_displays :: [
	// `-d gfx_window=virtual:<displays>` lists that do not compile
	'1280x', 'x720', '1280x720@0', '1280x720@abc', '12a0x720', '1280x720,', '1280*720',
]

fn test_virtual_window() {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or { panic(err.msg()) }
	res := os.execute('"${w_bin}" -d gfx_window=virtual -b vm run "${c_window_virtual_testdata}"'@(a), a)
	assert res.exit_code == 0, 'virtual window run failed:\n${res.output}'
	assert res.output.contains('virtual window ok'), 'virtual window did not complete:\n${res.output}'
}

fn test_virtual_displays() {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or { panic(err.msg()) }
	displays :: '1280x720,1600x1200@2,1500x900@1.5'
	res := os.execute('"${w_bin}" -d gfx_window=virtual:${displays} -b vm run "${c_window_virtual_displays_testdata}"'@(a), a)
	assert res.exit_code == 0, 'virtual displays run failed:\n${res.output}'
	assert res.output.contains('virtual displays ok'), 'virtual displays did not complete:\n${res.output}'
}

fn test_invalid_virtual_displays() {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or { panic(err.msg()) }
	cmds := []string{@allocator: a}
	for displays in c_invalid_virtual_displays {
		cmds << '"${w_bin}" -d gfx_window=virtual:${displays} -b vm run "${c_window_virtual_invalid_testdata}"'@(a)
	}
	results :: jobs.execute(cmds, allocator: a)
	for i, result in results {
		display_spec :: c_invalid_virtual_displays[i].all_after_last(',', a)
		expected :: 'gfx: invalid display "${display_spec}" in `-d gfx_window=virtual:<displays>`'@(a)
		assert result.exit_code != 0, '`${c_invalid_virtual_displays[i]}` compiled:\n${result.output}'
		assert result.output.contains(expected), '`${c_invalid_virtual_displays[i]}` gave:\n${result.output}'
	}
}

fn test_unknown_window_system() {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or { panic(err.msg()) }
	res := os.execute('"${w_bin}" -d gfx_window=wayland2 -b vm run "${c_window_virtual_invalid_testdata}"'@(a), a)
	assert res.exit_code != 0, '`-d gfx_window=wayland2` compiled:\n${res.output}'
	assert res.output.contains('gfx: unknown `-d gfx_window=wayland2`'), res.output
}
