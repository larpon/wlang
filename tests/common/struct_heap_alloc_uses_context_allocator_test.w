$import mem

struct Item {
	id  int
	qty int
}

fn in_range(p usize, base usize, cap u64) bool {
	return p >= base && p < base + usize(cap)
}

fn test_struct_heap_alloc_uses_context_allocator() {
	arena := mem.make_arena(cap: 4096)
	defer {
		arena.free()
	}
	a :: arena.allocator()
	before := arena.offset
	push_context {
		context.@allocator = a
		it := &Item{id: 1, qty: 2}
		assert it.id == 1
		assert it.qty == 2
		it.qty = 5
		assert it.qty == 5
		assert in_range(usize(&void(it)), usize(arena.base), arena.cap)
	}
	assert arena.offset > before
}
