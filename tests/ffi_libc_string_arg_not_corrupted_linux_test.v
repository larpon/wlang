import w.asserts

fn test_ffi_libc_strlen_of_w_string() {
	$if linux {
		v := asserts.interpret_code("
			libc :: \$system_library 'libc'
			fn strlen(s &char) usize \$foreign libc
			fn run() usize {
				s := 'abcdefghij'
				return strlen(s.str)
			}
			run()
		")!
		got := v.as_usize()
		assert got == 10, 'expected strlen("abcdefghij") = 10, but got ${got}'
	}
}

fn test_ffi_libc_string_buffer_unchanged_after_call() {
	$if linux {
		v := asserts.interpret_code("
			libc :: \$system_library 'libc'
			fn strlen(s &char) usize \$foreign libc
			fn run() usize {
				s := 'abcdefghij'
				strlen(s.str)
				return strlen(s.str)
			}
			run()
		")!
		got := v.as_usize()
		assert got == 10, 'expected second strlen("abcdefghij") = 10, but got ${got}'
	}
}

fn test_ffi_libc_pointer_to_char_in_atoi() {
	$if linux {
		v := asserts.interpret_code("
			libc :: \$system_library 'libc'
			fn atoi(s &char) int \$foreign libc
			fn run() int {
				s := '98765'
				return atoi(s.str)
			}
			run()
		")!
		got := v.as_int()
		assert got == 98765, 'expected atoi("98765") = 98765, but got ${got}'
	}
}
