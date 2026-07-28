struct Point {
	x int
}

fn (a &Point) == (b &Point) bool {
	return a.x == b.x
}

fn (a Point) == (b Point) bool {
	return a.x == b.x
}

fn main() {
	p := Point{x: 1}
	_ = p
}
