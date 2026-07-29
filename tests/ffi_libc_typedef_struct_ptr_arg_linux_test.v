// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w.build

const c_ffi_typedef_struct_program = "libc :: \$system_library 'libc'
\$c libc {
	#include <time.h>
	\$flag .ld -lc
}

@[typedef]
struct c_ts {
	tv_sec  i64
	tv_nsec i64
}

fn c_clock_gettime(clk int, ts &c_ts) int \$foreign libc 'clock_gettime'

fn main() {
	ts := c_ts{}
	if c_clock_gettime(1, &ts) != 0 {
		println('clock_gettime failed')
		return
	}
	println(ts.tv_sec > 0)
}
"

fn strict_cc() string {
	for cc in ['gcc', 'clang'] {
		os.find_abs_path_of_executable(cc) or { continue }
		return '${cc} -Werror=incompatible-pointer-types'
	}
	return ''
}

fn test_typedef_struct_ptr_arg_compiles_with_a_strict_cc() {
	$if linux {
		cc := strict_cc()
		if cc == '' {
			eprintln('[${@FN}] no gcc/clang found - skipping')
			return
		}
		w_bin := build.w(name: 'w_ffi_typedef_struct_ptr_arg_test') or { panic(err) }
		prog := os.join_path(os.temp_dir(), 'w_ffi_typedef_struct_ptr_arg.w')
		os.write_file(prog, c_ffi_typedef_struct_program) or { panic(err) }
		defer {
			os.rm(prog) or {}
		}

		res := os.execute('${w_bin} --cc="${cc}" -b c run ${prog}')
		assert res.exit_code == 0, 'expected success with --cc="${cc}", got:\n${res.output}'
		assert res.output.contains('true'), 'unexpected output:\n${res.output}'

		res_vm := os.execute('${w_bin} run ${prog}')
		assert res_vm.exit_code == 0, 'expected success on the VM, got:\n${res_vm.output}'
		assert res_vm.output.contains('true'), 'unexpected VM output:\n${res_vm.output}'
	}
}
