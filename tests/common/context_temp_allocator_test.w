$import mem

fn test_context_temp_allocator() {
	a :: context.temp_allocator.alloc(8)
	b :: context.temp_allocator.alloc(8)
	assert a != nil
	assert b != nil
	assert a != b
	context.temp_allocator.free(a) // no-op for an arena

	m :: context.@allocator.alloc(8)
	assert m != nil
	context.@allocator.free(m)

	arena := mem.make_arena(cap: 1024)
	context.temp_allocator = arena.allocator()

	p1 :: context.temp_allocator.alloc(16)
	assert p1 != nil
	off_after_one :: arena.offset
	assert off_after_one > 0

	p2 :: context.temp_allocator.alloc(16)
	assert p2 != p1
	assert arena.offset > off_after_one

	arena.reset()
	assert arena.offset == 0

	p3 :: context.temp_allocator.alloc(16)
	assert p3 == p1

	arena.free()
}
