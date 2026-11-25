// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c
}

$import os
$import w.cc
$import w.exe
$import w.util.jobs

// NOTE: This test is for testing C backend programs with gcc or clang *ONLY*.
//
// For example, currently W's VM has no OS thread support (threads works but is executed in sync order).
// Certain async code thus need to be tested on the C backend only :/
fn test_c_gcc_or_clang_backend_only_programs() {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or {
		assert false, 'failed to find the W executable: ${err.msg()}'
		return
	}

	files :: os.walk_ext(@code.dir, '.w', allocator: a)
	assert files.len > 0, 'no `.w` files found under ${@code.dir}'

	cc_prod :: cc.cc_command('', .prod, a) or {
		panic('[${@code.fn}] no strict C compiler (gcc/clang) found')
	}.join(' ', a)

	cc_arg :: ' -cc "${cc_prod} -Werror=implicit-function-declaration"'@(a)

	programs := []string{@allocator: a}
	cmds := []string{@allocator: a}
	for file in files {
		if file.ends_with('_test.w') {
			continue
		}
		programs << file
		cmds << '"${w_bin}"${cc_arg} -b c run "${file}"'@(a)
	}
	eprintln('[INFO] running ${programs.len} programs')
	results :: jobs.execute(cmds, allocator: a)

	failures := []string{@allocator: a}
	for i, res in results {
		if res.exit_code != 0 {
			failures << '${programs[i]} exited ${res.exit_code}:\n${res.output}'@(a)
		}
	}

	for failure in failures {
		eprintln('[ERROR] ${failure}')
	}
	assert failures.len == 0, '${failures.len} C backend program(s) failed (see above)'
}
