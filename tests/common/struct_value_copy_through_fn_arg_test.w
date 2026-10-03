struct Point {
	x int
	y int
}

fn mutate_value(p Point) {
	p.x = 99
	p.y = 99
}

fn mutate_pointer(p &Point) {
	p.x = 99
	p.y = 99
}

fn test_struct_value_copy_through_fn_arg() {
	a := Point{x: 1, y: 2}
	mutate_value(a)
	assert a.x == 1
	assert a.y == 2

	b := Point{x: 1, y: 2}
	mutate_pointer(&b)
	assert b.x == 99
	assert b.y == 99
}
