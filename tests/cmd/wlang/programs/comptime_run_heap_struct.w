struct Point {
	x int
	y int
}

fn make_point() int {
	p := &Point{x: 5, y: 6}
	return p.x + p.y
}

fn main() {
	r :: $run make_point()
	println(r.str())
	assert r == 11
}
