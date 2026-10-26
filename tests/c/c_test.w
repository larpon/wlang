// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c
}

$import os
$import w.exe

// strict_cc returns the first strict C compiler (gcc/clang) found, or `''`.
fn strict_cc() string {
	for _, cc in [2]string{'gcc', 'clang'} {
		os.find_abs_path_of_executable(cc, context.temp_allocator) or { continue }
		return cc
	}
	return ''
}

// NOTE: This test is for testing C backend programs *ONLY*.
//
// For example, currently W's VM has no OS thread support (threads works but is executed in sync order).
// Certain async code thus need to be tested on the C backend only :/
fn test_c_backend_only_programs() {
	a := context.temp_allocator
	w_bin := exe.w(allocator: a) or {
		assert false, 'failed to find the W executable: ${err.msg()}'
		return
	}
	if os.execute('tcc -v', a).exit_code != 0 && os.execute('cc --version', a).exit_code != 0 {
		assert false, 'no C compiler (tcc/cc) found'
		return
	}

	files := os.walk_ext(@code.dir, '.w', allocator: a)
	assert files.len > 0, 'no `.w` files found under ${@code.dir}'

	cc := strict_cc()
	cc_arg := if cc == '' { '' } else { ' -cc "${cc} -Werror=implicit-function-declaration"'@(a) }
	if cc == '' {
		eprintln('[${@code.fn}] no strict C compiler (gcc/clang) found')
	}

	failures := []string{@allocator: a}
	for _, file in files {
		if file.ends_with('_test.w') {
			continue
		}
		eprintln('[INFO] running ${file}')
		res := os.execute('"${w_bin}"${cc_arg} -b c run "${file}"'@(a), a)
		if res.exit_code != 0 {
			failures << '${file} exited ${res.exit_code}:\n${res.output}'@(a)
		}
	}

	for _, failure in failures {
		eprintln('[ERROR] ${failure}')
	}
	assert failures.len == 0, '${failures.len} C backend program(s) failed (see above)'
}
