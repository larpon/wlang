// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w.build

fn available_cc() string {
	for cc in ['tcc', 'cc', 'gcc', 'clang'] {
		os.find_abs_path_of_executable(cc) or { continue }
		return cc
	}
	return ''
}

fn test_cc_flag_selects_compiler() {
	w_bin := build.w(name: 'w_cc_flag_test') or { panic(err) }
	cc := available_cc()
	if cc == '' {
		eprintln('[${@FN}] no C compiler found - skipping')
		return
	}
	prog := os.join_path(os.temp_dir(), 'w_cc_flag_hello.w')
	os.write_file(prog, 'fn main() {\n\tprintln("hi from cc flag")\n}\n') or { panic(err) }
	defer {
		os.rm(prog) or {}
	}

	res := os.execute('${w_bin} --cc=${cc} -b c run ${prog}')
	assert res.exit_code == 0, 'expected success with --cc=${cc}, got:\n${res.output}'
	assert res.output.contains('hi from cc flag'), 'unexpected output:\n${res.output}'

	res_multi := os.execute('${w_bin} --cc="${cc} -O1" -b c run ${prog}')
	assert res_multi.exit_code == 0, 'expected success with --cc="${cc} -O1", got:\n${res_multi.output}'
	assert res_multi.output.contains('hi from cc flag'), 'unexpected output:\n${res_multi.output}'
}

fn test_cc_flag_missing_compiler_errors() {
	w_bin := build.w(name: 'w_cc_flag_test') or { panic(err) }
	prog := os.join_path(os.temp_dir(), 'w_cc_flag_missing.w')
	os.write_file(prog, 'fn main() {\n\tprintln("x")\n}\n') or { panic(err) }
	defer {
		os.rm(prog) or {}
	}

	res := os.execute('${w_bin} --cc=this-cc-does-not-exist -b c run ${prog}')
	assert res.exit_code != 0, 'expected failure for a missing --cc compiler'
	assert res.output.contains('not found'), 'expected a "not found" error, got:\n${res.output}'
}

fn test_cflags_and_ldflags_reach_the_c_build() {
	w_bin := build.w(name: 'w_cc_flag_test') or { panic(err) }
	cc := available_cc()
	if cc == '' {
		eprintln('[${@FN}] no C compiler found - skipping')
		return
	}
	prog := os.join_path(os.temp_dir(), 'w_cc_extra_flags.w')
	os.write_file(prog, 'fn main() {\n\tprintln("hi from extra flags")\n}\n') or { panic(err) }
	defer {
		os.rm(prog) or {}
	}

	res := os.execute('${w_bin} --cc=${cc} --cflags=-DW_EXTRA_FLAG=1 --ldflags=-lc -b c run ${prog}')
	assert res.exit_code == 0, 'expected success with --cflags/--ldflags, got:\n${res.output}'
	assert res.output.contains('hi from extra flags'), 'unexpected output:\n${res.output}'

	// an unusable flag has to reach the compiler and fail the build, not be dropped
	bad := os.execute('${w_bin} --cc=${cc} --ldflags=-lw_no_such_library -b c run ${prog}')
	assert bad.exit_code != 0, 'expected failure for an unknown --ldflags library'

	// `-o <path>.c` writes no binary, so the flags show up in the note instead
	out_c := os.join_path(os.temp_dir(), 'w_cc_extra_flags.c')
	defer {
		os.rm(out_c) or {}
	}
	note := os.execute('${w_bin} --cflags=-IW_EXTRA_DIR --ldflags=-lw_extra -o ${out_c} ${prog}')
	assert note.exit_code == 0, 'expected success writing C source, got:\n${note.output}'
	assert note.output.contains('-IW_EXTRA_DIR'), 'expected the --cflags in the note, got:\n${note.output}'
	assert note.output.contains('-lw_extra'), 'expected the --ldflags in the note, got:\n${note.output}'
}
