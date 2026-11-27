// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.test.build

fn test_doctor() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_doctor_test', allocator: a) or { panic(err.msg()) }
	res := os.run([w_bin, 'doctor'], allocator: a)
	assert res.exit_code == 0, res.output
	for title in ['\tVersion ', '\tModules ', 'C compilers\n', '\tDefault ', 'Tools\n'] {
		assert res.output.contains(title), title
	}
	json := os.run([w_bin, 'doctor', '-json'], allocator: a)
	assert json.exit_code == 0, json.output
	assert json.output.starts_with('{"sections": [')
	assert json.output.contains('"title": "C compilers"')
	assert json.output.contains('"status": "ok"')
	bad := os.run([w_bin, 'doctor', '-x'], allocator: a)
	assert bad.exit_code == 1
	assert bad.output.contains('unknown argument `-x`')
}
