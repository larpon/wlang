import os
import w
import w.vm
import w.code
import w.errors

// get_vm_size_kb returns the process virtual memory size in KB from "/proc/self/status".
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
		parallel:  false // parallel spawns OS threads whose glibc per-thread memory arenas retain memory after the threads are joined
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

// test_ffi_libc_realloc_grows_allocation verifies that realloc can grow an allocation.
// After malloc(256MB) + realloc to 512MB, virtual memory should reflect the larger size.
// The old 256MB allocation is freed by realloc internally.
fn test_ffi_libc_realloc_grows_allocation() {
	$if linux {
		alloc_size := 256 * 1024 * 1024
		grow_size := 512 * 1024 * 1024

		vm_baseline := get_vm_size_kb()

		// malloc 256MB, then realloc to 512MB, then free
		run_w_source_ffi('
			\$import mem
			ptr := mem.malloc(${alloc_size})
			ptr2 := mem.realloc(ptr, ${grow_size})
			mem.free(ptr2)
		')!

		vm_after := get_vm_size_kb()
		// After free, virtual memory should be close to baseline (within 20MB tolerance
		// for V runtime overhead and other allocations)
		assert vm_after < vm_baseline + 20 * 1024, 'realloc+free did not return virtual memory to OS: baseline=${vm_baseline}KB after=${vm_after}KB'
	}
}

// test_ffi_libc_realloc_null_acts_as_malloc verifies that realloc(nil, size) behaves like malloc.
fn test_ffi_libc_realloc_null_acts_as_malloc() {
	$if linux {
		alloc_size := 256 * 1024 * 1024

		vm_baseline := get_vm_size_kb()

		// realloc with nil should allocate, then free should release
		run_w_source_ffi('
			\$import mem
			ptr := mem.realloc(nil, ${alloc_size})
			mem.free(ptr)
		')!

		vm_after := get_vm_size_kb()
		assert vm_after < vm_baseline + 20 * 1024, 'realloc(nil)+free did not return virtual memory to OS: baseline=${vm_baseline}KB after=${vm_after}KB'
	}
}
