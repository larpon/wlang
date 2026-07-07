struct Point {
	x int
	y int
}

fn make_sum() int {
	p := &Point{x: 5, y: 6}
	return p.x + p.y
}
