// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.test.build

fn available_cc() string {
	for cc in ['tcc', 'cc', 'gcc', 'clang'] {
		os.find_abs_path_of_executable(cc, context.temp_allocator) or { continue }
		return cc
	}
	return ''
}

fn test_cc_flag_selects_compiler() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_cc_flag_test', allocator: a) or { panic(err.msg()) }
	cc := available_cc()
	if cc == '' {
		assert false, 'no C compiler (tcc/cc/gcc/clang) found'
		return
	}
	// NOTE: PID to keep VM and C run separate
	prog := os.join_path(os.w_tmp_dir(a), 'w_cc_flag_hello_${os.getpid()}.w'@(a), a)
	os.write_file(prog, 'fn main() {\n\tprintln("hi from cc flag")\n}\n', a) or { panic(err.msg()) }
	defer {
		os.rm(prog, a) or {}
	}

	res := os.execute('${w_bin} -cc ${cc} -b c run ${prog}'@(a), a)
	assert res.exit_code == 0, 'expected success with -cc ${cc}, got:\n${res.output}'
	assert res.output.contains('hi from cc flag'), 'unexpected output:\n${res.output}'

	res_multi := os.execute('${w_bin} -cc "${cc} -O1" -b c run ${prog}'@(a), a)
	assert res_multi.exit_code == 0, 'expected success with -cc "${cc} -O1", got:\n${res_multi.output}'
	assert res_multi.output.contains('hi from cc flag'), 'unexpected output:\n${res_multi.output}'
}

fn test_cc_flag_missing_compiler_errors() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_cc_flag_test', allocator: a) or { panic(err.msg()) }
	prog := os.join_path(os.w_tmp_dir(a), 'w_cc_flag_missing_${os.getpid()}.w'@(a), a)
	os.write_file(prog, 'fn main() {\n\tprintln("x")\n}\n', a) or { panic(err.msg()) }
	defer {
		os.rm(prog, a) or {}
	}

	res := os.execute('${w_bin} -cc this-cc-does-not-exist -b c run ${prog}'@(a), a)
	assert res.exit_code != 0, 'expected failure for a missing -cc compiler'
	assert res.output.contains('not found'), 'expected a "not found" error, got:\n${res.output}'
}

fn test_cflags_and_ldflags_reach_the_c_build() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_cc_flag_test', allocator: a) or { panic(err.msg()) }
	cc := available_cc()
	if cc == '' {
		assert false, 'no C compiler (tcc/cc/gcc/clang) found'
		return
	}
	prog := os.join_path(os.w_tmp_dir(a), 'w_cc_extra_flags_${os.getpid()}.w'@(a), a)
	os.write_file(prog, 'fn main() {\n\tprintln("hi from extra flags")\n}\n', a) or { panic(err.msg()) }
	defer {
		os.rm(prog, a) or {}
	}

	res := os.execute('${w_bin} -cc ${cc} -cflags -DW_EXTRA_FLAG=1 -ldflags -lc -b c run ${prog}'@(a), a)
	assert res.exit_code == 0, 'expected success with -cflags/-ldflags, got:\n${res.output}'
	assert res.output.contains('hi from extra flags'), 'unexpected output:\n${res.output}'

	// an unusable flag has to reach the compiler and fail the build, not be dropped
	bad := os.execute('${w_bin} -cc ${cc} -ldflags -lw_no_such_library -b c run ${prog}'@(a), a)
	assert bad.exit_code != 0, 'expected failure for an unknown -ldflags library'

	// `-o <path>.c` writes no binary, so the flags show up in the note instead
	out_c := os.join_path(os.w_tmp_dir(a), 'w_cc_extra_flags_${os.getpid()}.c'@(a), a)
	defer {
		os.rm(out_c, a) or {}
	}
	note := os.execute('${w_bin} -cflags -IW_EXTRA_DIR -ldflags -lw_extra -o ${out_c} ${prog}'@(a), a)
	assert note.exit_code == 0, 'expected success writing C source, got:\n${note.output}'
	assert note.output.contains('-IW_EXTRA_DIR'), 'expected the -cflags in the note, got:\n${note.output}'
	assert note.output.contains('-lw_extra'), 'expected the -ldflags in the note, got:\n${note.output}'
}

fn test_cflags_override_a_guarded_c_block_define() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_cc_flag_test', allocator: a) or { panic(err.msg()) }
	prog := os.join_path(os.w_tmp_dir(a), 'w_cc_guarded_define_${os.getpid()}.w'@(a), a)
	src := r"libc :: $system_library 'libc'
$c libc {
	#ifndef W_GUARDED_VALUE
	#define W_GUARDED_VALUE 7
	#endif
	#define w_guarded_value() W_GUARDED_VALUE
}

fn guarded_value() int $foreign libc 'w_guarded_value'

fn main() {
	println('value: ${guarded_value()}')
}
"
	os.write_file(prog, src, a) or { panic(err.msg()) }
	defer {
		os.rm(prog, a) or {}
	}

	res := os.execute('${w_bin} -b c run ${prog}'@(a), a)
	assert res.output.contains('value: 7'), 'expected the `#ifndef` default, got:\n${res.output}'
	res_d := os.execute('${w_bin} -cflags -DW_GUARDED_VALUE=3 -b c run ${prog}'@(a), a)
	assert res_d.output.contains('value: 3'), 'expected the -cflags define, got:\n${res_d.output}'
}
