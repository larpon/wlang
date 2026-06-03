struct Point {
	x int
	y int
}

fn (p Point) used_method() int {
	return p.x
}

fn (p Point) unused_method() int {
	return p.y
}

fn main() {
	p := Point{x: 1, y: 2}
	p.used_method()
}
