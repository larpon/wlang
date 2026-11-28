// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.cc
$import w.test.build

fn test_cc_flag_selects_compiler() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_cc_flag_test', allocator: a) or { panic(err.msg()) }
	compiler :: cc.cc_command('', .any, a) or {
		assert false, err.msg()
		return
	}.join(' ', a)

	// NOTE: PID to keep VM and C run separate
	prog := os.join_path(os.w_tmp_dir(a), 'w_cc_flag_hello_${os.getpid()}.w'@(a), a)
	os.write_file(prog, 'fn main() {\n\tprintln("hi from cc flag")\n}\n', a) or { panic(err.msg()) }
	defer {
		os.rm(prog, a) or {}
	}

	res := os.execute('${w_bin} -cc ${compiler} -b c run ${prog}'@(a), a)
	assert res.exit_code == 0, 'expected success with -cc ${compiler}, got:\n${res.output}'
	assert res.output.contains('hi from cc flag'), 'unexpected output:\n${res.output}'

	res_multi := os.execute('${w_bin} -cc "${compiler} -O1" -b c run ${prog}'@(a), a)
	assert res_multi.exit_code == 0, 'expected success with -cc "${compiler} -O1", got:\n${res_multi.output}'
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
	compiler :: cc.cc_command('', .any, a) or {
		assert false, err.msg()
		return
	}.join(' ', a)
	prog := os.join_path(os.w_tmp_dir(a), 'w_cc_extra_flags_${os.getpid()}.w'@(a), a)
	os.write_file(prog, 'fn main() {\n\tprintln("hi from extra flags")\n}\n', a) or { panic(err.msg()) }
	defer {
		os.rm(prog, a) or {}
	}

	res := os.execute('${w_bin} -cc ${compiler} -cflags -DW_EXTRA_FLAG=1 -ldflags -lc -b c run ${prog}'@(a), a)
	assert res.exit_code == 0, 'expected success with -cflags/-ldflags, got:\n${res.output}'
	assert res.output.contains('hi from extra flags'), 'unexpected output:\n${res.output}'

	// an unusable flag has to reach the compiler and fail the build, not be dropped
	bad := os.execute('${w_bin} -cc ${compiler} -ldflags -lw_no_such_library -b c run ${prog}'@(a), a)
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

fn test_cflags_reach_the_comptime_c_build() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_cc_flag_test', allocator: a) or { panic(err.msg()) }
	prog := os.join_path(os.w_tmp_dir(a), 'w_cc_comptime_define_${os.getpid()}.w'@(a), a)
	src := r"libc :: $system_library 'libc'
$c libc {
	#ifndef W_COMPTIME_VALUE
	#define W_COMPTIME_VALUE 7
	#endif
	#define w_comptime_value() W_COMPTIME_VALUE
}

fn comptime_value() int $foreign libc 'w_comptime_value'

fn value() int {
	return comptime_value()
}

baked :: $run value()

fn main() {
	println('baked: ${baked}')
}
"
	os.write_file(prog, src, a) or { panic(err.msg()) }
	defer {
		os.rm(prog, a) or {}
	}

	res := os.execute('${w_bin} -b c -comptime-backend c run ${prog}'@(a), a)
	assert res.output.contains('baked: 7'), 'expected the `#ifndef` default in the `\$run` value, got:\n${res.output}'
	// test cache invalidation for same C source but other flags
	res_d := os.execute('${w_bin} -cflags -DW_COMPTIME_VALUE=3 -b c -comptime-backend c run ${prog}'@(a), a)
	assert res_d.output.contains('baked: 3'), 'expected the -cflags define in the `\$run` value, got:\n${res_d.output}'
}

fn test_guarded_c_block_define_goes_before_includes() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_cc_flag_test', allocator: a) or { panic(err.msg()) }
	prog := os.join_path(os.w_tmp_dir(a), 'w_cc_guarded_feature_${os.getpid()}.w'@(a), a)
	src := r"libc :: $system_library 'libc'
$c libc {
	#if !defined(W_NO_FEATURE)
	#define W_FEATURE_MACRO 1
	#endif
	#ifndef _WIN32
	#include <errno.h>
	#endif
	#define w_feature_value() W_FEATURE_MACRO
}

fn feature_value() int $foreign libc 'w_feature_value'

fn main() {
	println('value: ${feature_value()}')
}
"
	os.write_file(prog, src, a) or { panic(err.msg()) }
	out_c := os.join_path(os.w_tmp_dir(a), 'w_cc_guarded_feature_${os.getpid()}.c'@(a), a)
	defer {
		os.rm(prog, a) or {}
		os.rm(out_c, a) or {}
	}

	res := os.execute('${w_bin} -o ${out_c} ${prog}'@(a), a)
	assert res.exit_code == 0, 'expected success writing C source, got:\n${res.output}'
	c_src := os.read_file(out_c, a) or { panic(err.msg()) }
	stdio_pos := c_src.index('#include <stdio.h>') or { -1 }
	define_pos := c_src.index('#define W_FEATURE_MACRO') or { -1 }
	errno_pos := c_src.index('#include <errno.h>') or { -1 }
	assert define_pos >= 0 && define_pos < stdio_pos, 'expected the guarded `#define` before the includes'
	assert errno_pos > stdio_pos, 'expected the guarded `#include` after the prologue includes'
}
