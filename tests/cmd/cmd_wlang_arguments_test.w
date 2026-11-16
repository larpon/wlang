// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w.build
$import w.exe

fn build_w(a mem.Allocator) string {
	return build.w(name: 'w_arguments_test', allocator: a) or { panic(err.msg()) }
}

fn test_arguments_picks_up_args() {
	a := context.temp_allocator
	w_bin := build_w(a)
	code := 'fn main() { for a in arguments() { println(a) } }'
	res := os.execute('"${w_bin}" -e \'${code}\' alpha beta gamma'@(a), a)
	assert res.exit_code == 0, res.output
	assert res.output == '${exe.name(a)}\nalpha\nbeta\ngamma\n'@(a), res.output
}

fn test_arguments_none() {
	a := context.temp_allocator
	w_bin := build_w(a)
	code := 'fn main() { a := arguments() println(a.len) }'
	res := os.execute('"${w_bin}" -e \'${code}\''@(a), a)
	assert res.exit_code == 0, res.output
	assert res.output == '1\n', res.output
}

fn test_arguments_file() {
	a := context.temp_allocator
	w_bin := build_w(a)
	w_file := os.join_path(os.w_tmp_dir(a), 'w_arguments_file_mode_${os.getpid()}.w'@(a), a)
	os.write_file(w_file, 'fn main() {
	a := arguments()
	println(a[1])
	println(a[2])
}', a) or {
		panic(err.msg())
	}
	defer {
		os.rm(w_file, a) or {}
	}
	res := os.execute('"${w_bin}" -b vm run "${w_file}" one two'@(a), a)
	assert res.exit_code == 0, res.output
	assert res.output == 'one\ntwo\n', res.output
}

fn test_bare_file_without_run_errors() {
	a := context.temp_allocator
	w_bin := build_w(a)
	w_file := os.join_path(os.w_tmp_dir(a), 'w_bare_file_mode_${os.getpid()}.w'@(a), a)
	os.write_file(w_file, 'fn main() { println("hi") }', a) or { panic(err.msg()) }
	defer {
		os.rm(w_file, a) or {}
	}
	res := os.execute('"${w_bin}" "${w_file}"'@(a), a)
	assert res.exit_code != 0, 'expected non-zero exit for bare file invocation, got:\n${res.output}'
	assert res.output.contains('use `${exe.name(a)} run <file.w>` to build and run W programs'@(a)), res.output
}

fn test_flags_after_run_error() {
	a := context.temp_allocator
	w_bin := build_w(a)
	w_file := os.join_path(os.w_tmp_dir(a), 'w_flags_after_run_${os.getpid()}.w'@(a), a)
	os.write_file(w_file, 'fn main() { println("hi") }', a) or { panic(err.msg()) }
	defer {
		os.rm(w_file, a) or {}
	}

	r1 := os.execute('"${w_bin}" -b vm run -e \'println(1)\''@(a), a)
	assert r1.exit_code != 0, 'expected non-zero exit for `run -e`, got:\n${r1.output}'
	assert r1.output.contains('flags must appear before `run`'), r1.output

	r2 := os.execute('"${w_bin}" -b vm run -dump "${w_file}"'@(a), a)
	assert r2.exit_code != 0, 'expected non-zero exit for `run -dump`, got:\n${r2.output}'
	assert r2.output.contains('flags must appear before `run`'), r2.output
}

fn test_dash_program_args_after_input_pass_through() {
	a := context.temp_allocator
	w_bin := build_w(a)
	code := 'fn main() { for a in arguments() { println(a) } }'
	res := os.execute('"${w_bin}" -b vm run \'${code}\' --verbose -x foo'@(a), a)
	assert res.exit_code == 0, res.output
	assert res.output == '${exe.name(a)}\n--verbose\n-x\nfoo\n'@(a), res.output
}

fn test_run_without_backend_errors() {
	a := context.temp_allocator
	w_bin := build_w(a)
	res := os.execute('"${w_bin}" run \'println(1)\''@(a), a)
	assert res.exit_code != 0, 'expected non-zero exit for `run` without `-b`, got:\n${res.output}'
	assert res.output.contains('`${exe.name(a)} run` requires a backend'@(a)), res.output
}
