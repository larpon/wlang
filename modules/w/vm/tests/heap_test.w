$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_no_heap_leaks_after_array_push() {
	code := 'a := [1, 2, 3]'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	cpres.run()
	assert cpres.vm.data_ip == 0, 'expected the frame data stack to be unwound, got ${cpres.vm.data_ip}'
}

fn test_no_heap_leaks_after_array_push_in_fn() {
	code := 'fn main() { a := [1, 2, 3]; println(a) }'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	cpres.run()
	assert cpres.vm.data_ip == 0, 'expected the frame data stack to be unwound, got ${cpres.vm.data_ip}'
}

fn test_no_heap_leaks_after_multiple_array_ops() {
	code := 'a := []int{}; a << 1; a << 2; a << 3; a.pop(); a << 4'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	cpres.run()
	assert cpres.vm.data_ip == 0, 'expected the frame data stack to be unwound, got ${cpres.vm.data_ip}'
}

fn test_frame_data_is_unwound_before_and_after_execution() {
	code := 'a := [1, 2, 3]'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	assert cpres.vm.data_ip == 0, 'expected the frame data stack to be unwound before execution'
	cpres.run()
	assert cpres.vm.data_ip == 0, 'expected the frame data stack to be unwound, got ${cpres.vm.data_ip}'
}
