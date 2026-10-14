$import mem

// Zero arena allocations should return unique addresses (like `malloc(0)`)
fn test_arena_zero_size_alloc_unique() {
	arena := mem.make_arena(cap: 4096)
	al := arena.allocator()
	p0 := al.alloc(0)
	p1 := al.alloc(8)
	p2 := al.alloc(0)
	p3 := al.alloc(0)
	assert p0 != p1
	assert p1 != p2
	assert p2 != p3
	arena.free()
	println('ok')
}
