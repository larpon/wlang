$import mem

enum Color {
	red
	green
	blue
}

enum Offset {
	a = 10
	b = 20
}

fn test_mem_clone_enum() {
	arena := mem.make_arena(cap: 1024)
	defer {
		arena.free()
	}
	alloc := arena.allocator()

	c := mem.clone(Color.green, alloc)
	assert $to.<Color>(c) == Color.green
	assert int($to.<Color>(c)) == 1

	r := mem.clone(Color.red, alloc)
	assert $to.<Color>(r) == Color.red

	o := mem.clone(Offset.b, alloc)
	assert $to.<Offset>(o) == Offset.b
	assert int($to.<Offset>(o)) == 20

	n := mem.new.<Color>(alloc)
	assert $to.<Color>(n) == Color.red

	println('${$to.<Color>(c)} ${$to.<Offset>(o)} ${$to.<Color>(n)}')
}
