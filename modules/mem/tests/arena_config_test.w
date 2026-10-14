$import mem

alloc_calls := 0
free_calls := 0

fn counting_proc(user_data &void, mode mem.AllocatorMode, size u64, ptr &void) &void {
	if mode == mem.AllocatorMode.alloc {
		alloc_calls = alloc_calls + 1
		return mem.malloc(usize(size))
	}
	if mode == mem.AllocatorMode.free {
		free_calls = free_calls + 1
		mem.free(ptr)
	}
	return nil
}

fn test_arena_config() {
	d := mem.make_arena(cap: 1024)
	assert d.label == 'w-arena'
	assert d.user_data == nil
	d.free()

	token := 123
	counting := mem.make_allocator(on_alloc: counting_proc)
	a := mem.make_arena(cap: 4096, allocator: counting, label: 'scratch', user_data: &token)
	assert alloc_calls == 1
	assert a.label == 'scratch'
	assert usize(a.user_data) == usize(&token)

	al :: a.allocator()
	raw :: al.alloc(8)
	assert raw != nil
	assert a.offset == 16
	assert alloc_calls == 1

	a.free()
	assert free_calls == 1
}
