$test {
	os: linux
}

libc :: $system_library 'libc'

fn posix_memalign(memptr &&void, alignment usize, size usize) int $foreign libc
fn free(ptr &void) $foreign libc

fn test_ffi_addr_of_writeback_double_pointer_linux() {
	ptr :&void: nil
	assert ptr == nil

	result := posix_memalign(&ptr, 16, 64)
	assert result == 0
	assert ptr != nil

	free(ptr)
}
