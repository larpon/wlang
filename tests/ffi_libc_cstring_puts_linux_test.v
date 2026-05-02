// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import w
import w.asserts

// test_ffi_libc_cstring_puts_writes_to_stdout verifies that a c'...' literal
// produces a valid null-terminated char* that libc's puts() can write to stdout.
fn test_ffi_libc_cstring_puts_writes_to_stdout() {
	$if linux {
		asserts.interpret_code("\$import os; os.puts(c'Hello from W!')", std: ~w.Std.zero()) or {
			panic(err.msg())
		}
	}
}

// test_ffi_libc_cstring_in_fn_main verifies c'...' works inside fn main().
fn test_ffi_libc_cstring_in_fn_main() {
	$if linux {
		asserts.interpret_code("
\$import os
fn main() {
	os.puts(c'Hello from W!')
}",
			std: ~w.Std.zero()
		) or { panic(err.msg()) }
	}
}
