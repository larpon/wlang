$test {
	os: linux
}

$import mem
$import os

// vm_size_kb returns the process virtual memory size in KiB from `/proc/self/status`.
fn vm_size_kb() i64 {
	a :: context.temp_allocator
	content := os.read_file('/proc/self/status', a) or { panic(err.msg()) }
	for line in content.split('\n', a) {
		if line.starts_with('VmSize:') {
			parts := line.fields(a)
			if parts.len != 3 || parts[2] != 'kB' {
				panic('unexpected VmSize line: ${line}')
			}
			kb := parts[1].i64()
			if kb <= 0 {
				panic('unexpected VmSize value: ${line}')
			}
			return kb
		}
	}
	panic('no VmSize line in /proc/self/status')
	return 0
}

fn test_ffi_libc_malloc_allocates_and_free_releases_virtual_memory() {
	// 256 MiB is above glibc's `M_MMAP_THRESHOLD`, so `malloc` maps it and `free` unmaps it
	alloc_size :: usize(256 * 1024 * 1024)
	baseline := vm_size_kb()
	p := mem.malloc(alloc_size)
	assert p != nil
	after_malloc := vm_size_kb()
	assert after_malloc > baseline + 200 * 1024
	mem.free(p)
	after_free := vm_size_kb()
	assert after_free < after_malloc - 200 * 1024
}
