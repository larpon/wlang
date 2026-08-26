struct Point {
	x int
}

fn main() {
	println($offsetof(Point.nope))
}
