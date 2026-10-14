$import mem

enum Color {
	red
	green
	blue
}

enum Offset {
	a = 7
	b = 9
}

fn test_heap_amp_enum() {
	p := &Color{}
	assert *p == Color.red
	*p = Color.blue
	assert *p == Color.blue
	assert int(*p) == 2

	o := &Offset{}
	assert *o == Offset.a
	assert int(*o) == 7

	// `@allocator: ...`
	arena := mem.make_arena(cap: 1024)
	defer {
		arena.free()
	}
	alloc := arena.allocator()
	a := &Color{@allocator: alloc}
	assert *a == Color.red
	*a = Color.green
	assert *a == Color.green

	b := &Offset{@allocator: alloc}
	assert *b == Offset.a
	b = &Offset{@allocator: alloc}
	*b = Offset.b
	assert *b == Offset.b
	assert int(*b) == 9

	println('${*p} ${*o} ${*a} ${*b}')
}
