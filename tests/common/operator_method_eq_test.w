struct Point {
	x int
	y int
}

fn (a &Point) == (b &Point) bool {
	return a.x == b.x
}

fn test_operator_method_eq() {
	p1 :: &Point{x: 1, y: 2}
	p2 :: &Point{x: 1, y: 2}
	assert p1.x == p2.x
	assert p1.y == p2.y
	a :: Point{x: 1, y: 2}
	b :: Point{x: 1, y: 999}
	assert a == b
	c := Point{x: 5, y: 2}
	assert !(a == c)
	println('ok')
}
