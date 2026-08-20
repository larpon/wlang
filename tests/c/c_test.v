// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w.build

const c_project_root = os.real_path(@VMODROOT)

const c_tests_root_path = os.join_path(c_project_root, 'tests', 'c')

fn strict_cc() string {
	for cc in ['gcc', 'clang'] {
		os.find_abs_path_of_executable(cc) or { continue }
		return cc
	}
	return ''
}

// NOTE: This test is for testing C backend programs *ONLY*.
//
// For example, currently W's VM has no OS thread support (threads works but is executed in sync order).
// Certain async code thus need to be tested on the C backend only :/
fn test_c_backend_only_programs() {
	w_bin := build.w(name: 'w_for_c_test') or {
		assert false, 'failed to build cmd/wlang: ${err.msg()}'
		return
	}
	if os.execute('tcc -v').exit_code != 0 && os.execute('cc --version').exit_code != 0 {
		eprintln('[${@FN}] no C compiler (tcc/cc) found - skipping')
		return
	}

	files := os.walk_ext(c_tests_root_path, '.w')
	assert files.len > 0, 'no `.w` files found under ${c_tests_root_path}'

	cc := strict_cc()
	cc_arg := if cc == '' { '' } else { ' --cc="${cc} -Werror=implicit-function-declaration"' }
	if cc == '' {
		eprintln('[${@FN}] no strict C compiler (gcc/clang) found')
	}

	mut failures := []string{}
	for file in files {
		eprintln('[INFO] running ${file}')
		res := os.execute('"${w_bin}"${cc_arg} -b c run "${file}"')
		if res.exit_code != 0 {
			failures << '${file} exited ${res.exit_code}:\n${res.output}'
		}
	}

	for failure in failures {
		eprintln('[ERROR] ${failure}')
	}
	assert failures.len == 0, '${failures.len} C backend program(s) failed (see above)'
}
