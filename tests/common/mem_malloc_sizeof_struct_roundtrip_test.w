$import mem

struct Point {
	x i32
	y i32
	z f64
}

fn test_mem_malloc_sizeof_struct_roundtrip() {
	p := &Point(mem.malloc(usize($sizeof(Point))))
	assert p != nil

	p.x = 3
	p.y = 4
	p.z = 5.5

	assert p.x == 3
	assert p.y == 4
	assert p.z == 5.5

	q :: *p
	assert q.x == 3
	assert q.y == 4
	assert q.z == 5.5

	mem.free(&void(p))
}
