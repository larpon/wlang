$import mem

struct Point {
	x int
	y int
}

fn test_mem_clone() {
	i := mem.clone(42)
	assert *i == 42

	s := mem.clone('hi')
	assert *s == 'hi'

	p := mem.clone(Point{x: 1, y: 2})
	assert (*p).y == 2

	ar := mem.make_arena(cap: 4096)
	n := mem.clone(7, ar.allocator())
	assert *n == 7
	q := mem.clone(Point{x: 3, y: 4}, ar.allocator())
	assert (*q).x == 3

	println('${*i} ${*s} ${(*p).y} ${*n} ${(*q).x}')
	ar.free()
}
