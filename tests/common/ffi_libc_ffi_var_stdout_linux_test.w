$test {
	os: linux
}

libc :: $system_library 'libc'

stdout :&void: $foreign libc
stderr :&void: $foreign libc

fn fflush(stream &void) int $foreign libc

fn test_ffi_libc_ffi_var_stdout_linux() {
	assert stdout != nil
	assert stderr != nil

	assert fflush(stdout) == 0
	assert fflush(stderr) == 0
}
