// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w.build

fn test_missing_ffi_flag_errors_on_c_target() {
	w_bin := build.w(name: 'w_ffi_flag_test') or { panic(err) }
	prog := os.join_path(os.temp_dir(), 'w_ffi_missing_flag.w')
	os.write_file(prog, "mylib :: \$system_library 'mylib'\nfn myfn() int \$foreign mylib 'real_myfn'\nfn main() {\n\tprintln(myfn())\n}\n") or {
		panic(err)
	}
	defer {
		os.rm(prog) or {}
	}

	res := os.execute('${w_bin} -b c run ${prog}')
	assert res.exit_code != 0, 'expected non-zero exit for a missing `\$flag`, got:\n${res.output}'
	assert res.output.contains('`mylib` is used but no C `\$flag` is set for it'), 'expected a missing-`\$flag` error, got:\n${res.output}'
}

fn test_missing_ffi_flag_is_c_target_only() {
	w_bin := build.w(name: 'w_ffi_flag_test') or { panic(err) }
	prog := os.join_path(os.temp_dir(), 'w_ffi_missing_flag_vm.w')
	os.write_file(prog, "mylib :: \$system_library 'mylib'\nfn myfn() int \$foreign mylib 'real_myfn'\nfn main() {\n\tprintln(myfn())\n}\n") or {
		panic(err)
	}
	defer {
		os.rm(prog) or {}
	}

	res := os.execute('${w_bin} run ${prog}')
	assert !res.output.contains('no C `\$flag` is set for it'), 'VM target must not raise the C `\$flag` error, got:\n${res.output}'
}
