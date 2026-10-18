$test {
	os: linux
	backends: c // TODO: too slow for the VM
}

$import os
$import w
$import w.code

uncertainty :: 16 * 1024

// vm_size_kb returns the process virtual memory size in KB from "/proc/self/status".
// For mmap backed allocations (> glibc's MMAP_THRESHOLD of ~128KB), it reflects malloc/free immediately.
fn vm_size_kb() i64 {
	content := os.read_file('/proc/self/status', context.temp_allocator) or {
		panic('reading /proc/self/status failed: ${err}')
	}
	for line in content.split('\n', context.temp_allocator) {
		if line.starts_with('VmSize:') {
			parts := line.fields(context.temp_allocator)
			if parts.len < 2 {
				panic('unexpected VmSize line: ${line}')
			}
			return parts[1].i64()
		}
	}
	panic('no VmSize line in /proc/self/status')
	return 0
}

// interpret_code runs `source` through the full W pipeline on the VM.
fn interpret_code(source string) {
	res := code.interpret(
		input:     w.Input{
			source: source
			type:   .code
		}
		allocator: context.@allocator
	) or { panic('code interpret failed: ${err}') }
	if res.vm.errors.len > 0 {
		panic('code interpret failed: ${res.vm.errors[0].text}')
	}
	if res.result != .ok {
		panic('code interpret did not run OK, it returned ${res.result}')
	}
	res.shutdown()
}

// test_ffi_libc_malloc_allocates_and_free_releases_virtual_memory checks that `mem.malloc` on the VM
// increases the process virtual memory and `mem.free` returns it to the OS.
fn test_ffi_libc_malloc_allocates_and_free_releases_virtual_memory() {
	// 256MB is above glibc's MMAP_THRESHOLD (~128KB), so malloc uses mmap().
	alloc_size :: 256 * 1024 * 1024

	vm_baseline := vm_size_kb()

	// The allocation is intentionally not freed.
	interpret_code('\$import mem\nmem.malloc(${alloc_size})')

	vm_after_malloc := vm_size_kb()
	assert vm_after_malloc > vm_baseline + 200 * 1024

	// The leaked 256MB is the new baseline: VmSize stays near `vm_after_malloc` if free works, +256MB otherwise.
	interpret_code('\$import mem
heap_mem := mem.malloc(${alloc_size})
mem.free(heap_mem)')

	vm_after_free := vm_size_kb()
	assert vm_after_free < vm_after_malloc + uncertainty
}
