$import mem

struct Point {
	x int
	y int = 7
}

struct AllocatorField {
	allocator int // user field `allocator` is allowed
}

fn test_struct_heap_init_at_allocator() {
	arena := mem.make_arena(cap: 1024)
	a := arena.allocator()

	p := &Point{x: 1, @allocator: a}
	assert p.x == 1
	assert p.y == 7
	p.x = 5
	assert p.x == 5

	q := &Point{@allocator: a}
	assert q.x == 0
	assert q.y == 7

	s := &Point{x: 1}
	s = &Point{x: 2, @allocator: a}
	assert s.x == 2
	assert s.y == 7

	r := &Point{x: 9}
	assert r.x == 9

	h := AllocatorField{allocator: 42}
	assert h.allocator == 42

	heap := &AllocatorField{allocator: 43}
	defer {
		context.@allocator.free(heap)
	}
	assert heap.allocator == 43

	arena.free()
	println('done')
}
