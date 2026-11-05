struct Point {
	x int
	y int
}

fn test_struct_value_copy() {
	a :: Point{x: 1, y: 2}
	b := a
	b.x = 99
	assert a.x == 1
	assert a.y == 2
	assert b.x == 99
	assert b.y == 2
}
