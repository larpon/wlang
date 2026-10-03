struct Point {
	x int
	y int
}

fn new_point(x int) &Point {
	return &Point{x: x, y: x + 1}
}

fn maybe_point(flag bool) &Point {
	if flag {
		return &Point{x: 1}
	}
	return &Point{x: 2}
}

fn test_struct_heap_return() {
	p := new_point(5)
	assert p.x == 5
	assert p.y == 6
	p.x = 10
	assert p.x == 10
	q := maybe_point(true)
	assert q.x == 1
	r := maybe_point(false)
	assert r.x == 2
	println('ok')
}
