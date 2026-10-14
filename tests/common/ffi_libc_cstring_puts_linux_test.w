$test {
	os: linux
}

$import os

fn test_ffi_libc_cstring_puts_writes_to_stdout() {
	// `puts` returns a nonnegative number on success
	assert os.puts(c'Hello from W!') >= 0
}
