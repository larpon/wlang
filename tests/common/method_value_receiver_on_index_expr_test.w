struct Point {
	x int
}

fn (p Point) bump() {
	p.x = p.x + 1
}

fn test_method_value_receiver_on_index_expr() {
	a := &Point{x: 5}
	ps := [a]
	ps[0].bump()
	assert a.x == 5
}
