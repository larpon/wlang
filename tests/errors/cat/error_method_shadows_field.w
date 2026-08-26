struct Point {
	x int
	y int
}

fn (p Point) x() int {
	return p.x
}

fn main() {
	p := Point{x: 1, y: 2}
	println(p.x())
}
