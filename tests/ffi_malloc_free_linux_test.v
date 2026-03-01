import os
import w
import w.vm
import w.code
import w.errors

// get_vm_size_kb returns the process virtual memory size in KB from "/proc/self/status".
// For mmap-backed allocations (> glibc's MMAP_THRESHOLD of ~128KB), this reflects malloc/free immediately
// making it a reliable probe without threads or sleep.
fn get_vm_size_kb() i64 {
	content := os.read_file('/proc/self/status') or { return 0 }
	for line in content.split('\n') {
		if line.starts_with('VmSize:') {
			parts := line.fields()
			if parts.len >= 2 {
				return parts[1].i64()
			}
		}
	}
	return 0
}

fn run_w_source_ffi(source string) ! {
	input := w.Input{
		source: source
		type:   .code
	}
	r, v, facts := code.interpret(
		vm_config: vm.Config{
			std: w.Std.err
		}
		input:     input
	) or { return error('code interpret failed: ${err.msg()}') }
	if v.errors.len > 0 {
		mut w_errors := ''
		for error in v.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
	assert r == .ok
}

// test_ffi_malloc_allocates_and_free_releases_virtual_memory verifies that:
// 1. (builtin) malloc actually increases process virtual memory (allocation works)
// 2. (builtin) free actually returns that virtual memory to the OS (free works)
fn test_ffi_malloc_allocates_and_free_releases_virtual_memory() {
	$if linux {
		// 256MB should be above glibc's MMAP_THRESHOLD (~128KB) so malloc uses mmap().
		alloc_size := 256 * 1024 * 1024

		vm_baseline := get_vm_size_kb()

		// Step 1: malloc without free. Proves malloc increases virtual memory.
		// The allocation is intentionally not freed here; it is reclaimed by the OS
		// when the test process exits.
		run_w_source_ffi('
			\$import mem
			mem.malloc(${alloc_size})
		')!

		vm_after_malloc := get_vm_size_kb()
		assert vm_after_malloc > vm_baseline + 200 * 1024, 'malloc(256MB) did not increase process virtual memory as expected: before=${vm_baseline}KB after=${vm_after_malloc}KB'

		// Step 2: malloc then free. The leaked 256MB from step 1 forms the new
		// baseline. If free works: VmSize stays near vm_after_malloc (net zero).
		// If free fails: VmSize grows by another 256MB.
		run_w_source_ffi('
			\$import mem
			heap_mem := mem.malloc(${alloc_size})
			mem.free(heap_mem)
		')!

		vm_after_free := get_vm_size_kb()
		assert vm_after_free < vm_after_malloc + 20 * 1024, 'free did not return virtual memory to OS: before_free=${vm_after_malloc}KB after_free=${vm_after_free}KB'
	}
}
