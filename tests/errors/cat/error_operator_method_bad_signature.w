struct Point {
	x int
}

fn (a &Point) == (b &Point) int {
	return a.x
}

fn main() {
	p := Point{x: 1}
	_ = p
}
