pub struct Point {
	x int
	y int
}

pub fn (p Point) sum() int {
	return p.x + p.y
}

pub fn make_point(x int, y int) Point {
	return Point{x: x, y: y}
}
