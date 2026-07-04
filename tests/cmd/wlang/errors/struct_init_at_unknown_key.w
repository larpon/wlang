struct Point {
	x int
}

fn main() {
	p := &Point{x: 1, @foo: 2}
	println(p.x.str())
}
