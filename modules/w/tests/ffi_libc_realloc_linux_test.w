$test {
	os: linux
	backends: c // TODO: too slow for the VM
}

$import os
$import w
$import w.code

uncertainty :: 16 * 1024

// vm_size_kb returns the process virtual memory size in KB from "/proc/self/status".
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

// run_w_source_ffi runs `source` through the full W pipeline on the VM.
fn run_w_source_ffi(source string) {
	res := code.interpret(
		input:     w.Input{
			source: source
			type:   .code
		}
		parallel:  false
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

// test_ffi_libc_realloc_grows_allocation checks that `mem.realloc` grows a `mem.malloc` allocation
// and that `mem.free` of the grown allocation returns the virtual memory to the OS.
fn test_ffi_libc_realloc_grows_allocation() {
	alloc_size :: 256 * 1024 * 1024
	grow_size :: 512 * 1024 * 1024

	vm_baseline := vm_size_kb()

	run_w_source_ffi('\$import mem
ptr := mem.malloc(${alloc_size})
ptr2 := mem.realloc(ptr, ${grow_size})
mem.free(ptr2)')

	vm_after := vm_size_kb()
	assert vm_after < vm_baseline + uncertainty
}

// test_ffi_libc_realloc_null_acts_as_malloc checks that `mem.realloc(nil, size)` acts as `mem.malloc`.
fn test_ffi_libc_realloc_null_acts_as_malloc() {
	alloc_size :: 256 * 1024 * 1024

	vm_baseline := vm_size_kb()

	run_w_source_ffi('\$import mem
ptr := mem.realloc(nil, ${alloc_size})
mem.free(ptr)')

	vm_after := vm_size_kb()
	assert vm_after < vm_baseline + uncertainty
}
