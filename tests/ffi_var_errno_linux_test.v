// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import w.asserts
import w.vm

const m = &vm.Memory{}

const errno_decl = "
libc :: \$system_library 'libc'
errno :int: \$foreign libc fn '__errno_location'
fn open(path &char, flags int) int \$foreign libc
"

fn test_ffi_var_getter_errno_read_after_failing_syscall() {
	$if linux {
		// open() on an invalid path sets errno to ENOENT (2).
		code := errno_decl +
			"
errno = 0
fd := open(c'/no/such/path/please/xyzzy', 0)
fd == -1 && errno == 2
"
		asserts.expect_last_popped_value({
			code: m.make_value(true)
		})!
	}
}

fn test_ffi_var_getter_errno_write_clears() {
	$if linux {
		code := errno_decl + "
_ := open(c'/no/such/path/please/xyzzy', 0)
errno = 0
errno
"
		asserts.expect_last_popped_value({
			code: m.make_value(0)
		})!
	}
}
