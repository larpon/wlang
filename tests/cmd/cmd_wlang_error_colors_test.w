// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os
$import w.exe

c_error_program :: '${@code.dir}/testdata/error_colors.w'

fn run_with_colors(colors string) os.Result {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or { panic(err.msg()) }
	return os.execute('W_COLORS=${colors} "${w_bin}" -b vm run "${c_error_program}"'@(a), a)
}

fn test_error_without_colors() {
	res :: run_with_colors('never')
	assert res.exit_code != 0
	assert res.output.contains('error_colors.w:2:9: error: string concatenation'), res.output
	assert !res.output.contains('\x1b['), res.output
}

fn test_error_with_colors() {
	res :: run_with_colors('always')
	assert res.exit_code != 0
	assert res.output.contains('\x1b[1merror_colors.w:2:9:\x1b[22m \x1b[31m\x1b[1merror:\x1b[22m\x1b[39m string concatenation'), res.output
	assert res.output.contains('\x1b[31m~\x1b[39m'), res.output
}
