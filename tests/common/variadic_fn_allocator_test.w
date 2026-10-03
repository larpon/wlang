$import mem

fn vjoin(parts ...int, a mem.Allocator) int {
	buf := a.alloc(8)
	a.free(buf)
	s := 0
	for p in parts {
		s = s + p
	}
	return s
}

fn test_variadic_fn_allocator() {
	assert vjoin(1, 2, 3, mem.default_allocator()) == 6
	assert vjoin(1, 2, 3) == 6
	assert vjoin(mem.default_allocator()) == 0
	assert vjoin() == 0
	println('ok')
}
