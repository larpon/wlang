struct Point {
	x int
	y int
}

fn (a &Point) == (b &Point) bool {
	return a.x == b.x && a.y == b.y
}

fn main() {
	p1 := &Point{x: 1, y: 2}
	p2 := &Point{x: 1, y: 2}
	assert p1.x == p2.x
	assert p1.y == p2.y
	println('ok')
}
