struct Point {
	x int
	y int
}

fn test_array_init_struct() {
	a := []Point{len: 3, init: Point{x: 1, y: 2}}
	assert a.len == 3
	assert a[0].x == 1
	assert a[0].y == 2
	assert a[2].x == 1
	assert a[2].y == 2

	d := []Point{len: 2}
	assert d.len == 2
	assert d[0].x == 0
	assert d[1].y == 0

	g := []Point{cap: 10, len: 1, init: Point{x: 5, y: 6}}
	assert g.cap == 10
	g << Point{x: 7, y: 8}
	assert g.len == 2
	assert g[1].x == 7
}
