// w:fmt off
struct Point {
	x int
}

fn (a &Point) + (b &Point) &Point {
	return a
}

fn main() {
}
