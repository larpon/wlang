// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // runs `wlang` with the `wasm` backend
}

$import os
$import w.exe

c_program :: 'fn main() {
	n := i64(1000000007)
	f := fn [n] (x int) i64 {
		return i64(x) * n
	}
	args := arguments()
	println(\'\${f(3)} \${args.len} \${args[args.len - 1]} \${1.5 * 3.0}\')
}
'

fn test_wasm_output_and_run() {
	a := context.temp_allocator
	w_bin := exe.w(allocator: a) or { panic(err.msg()) }
	tmp := os.w_tmp_dir(a)
	program := os.join_path(tmp, 'w_wasm_${os.getpid()}.w'@(a), a)
	module := os.join_path(tmp, 'w_wasm_${os.getpid()}.wasm'@(a), a)
	os.write_file(program, c_program, a) or { panic(err.msg()) }
	res := os.execute('"${w_bin}" -o "${module}" "${program}"'@(a), a)
	assert res.exit_code == 0, res.output
	bytes := os.read_file(module, a) or { panic(err.msg()) }
	os.rm(module, a) or {}
	assert bytes.len > 8
	assert bytes.substr(0, 8, a) == '\x00asm\x01\x00\x00\x00'
	node := os.find_abs_path_of_executable('node', a) or { '' }
	if node != '' {
		run := os.execute('"${w_bin}" -b wasm run "${program}" last'@(a), a)
		assert run.exit_code == 0, run.output
		assert run.output.trim_space(a) == '3000000021 2 last 4.5', run.output
	}
	os.rm(program, a) or {}
}
