$test {
	os: linux
}

libc :: $system_library 'libc'

errno :int: $foreign libc fn '__errno_location'

fn open(path &char, flags int) int $foreign libc

fn test_ffi_var_getter_errno_read_after_failing_syscall() {
	// `open` on a missing path sets `errno` to `ENOENT` (2)
	errno = 0
	fd := open(c'/no/such/path/please/xyzzy', 0)
	assert fd == -1
	assert errno == 2
}

fn test_ffi_var_getter_errno_write_clears() {
	_ := open(c'/no/such/path/please/xyzzy', 0)
	errno = 0
	assert errno == 0
}
