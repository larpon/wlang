$test {
	os: linux
}

libc :: $system_library 'libc'

optind :int: $foreign libc

fn test_ffi_libc_var_write_optind_linux() {
	optind = 7
	assert optind == 7

	optind = 1
	assert optind == 1

	optind = optind + 41
	assert optind == 42
}
