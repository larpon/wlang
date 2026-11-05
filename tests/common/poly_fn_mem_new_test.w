$import mem

struct Point {
	x int
	y int = 7
}

struct Box.<$T> {
	v $T
}

fn test_poly_fn_mem_new() {
	n :: mem.new.<int>()
	assert *n == 0
	p :: mem.new.<Point>()
	assert p.x == 0
	assert p.y == 7
	f :: mem.new.<f64>(mem.default_allocator())
	assert *f == 0.0
	b :: mem.new.<Box.<int>>()
	assert b.v == 0
}
