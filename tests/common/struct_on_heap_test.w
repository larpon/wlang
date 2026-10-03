struct Point {
	x int
	y int
}

fn (p &Point) set_x(x int) {
	p.x = x
}

fn (p Point) set_x_on_copy(x int) {
	p.x = x
}

fn test_struct_on_heap() {
	p := &Point{x: 5, y: 6}

	assert p.x == 5
	assert p.y == 6

	p.set_x_on_copy(200)
	assert p.x == 5
	p.set_x(42)
	assert p.x == 42

	println(p)
}
