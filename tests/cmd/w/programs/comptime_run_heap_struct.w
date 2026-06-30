struct Point {
	x int
	y int
}

fn make_point() int {
	p := &Point{x: 5, y: 6}
	return p.x + p.y
}

fn main() {
	// TODO: does this even make sense? In e.g. C you can not transfer comptime heap allocations?
	// Should probably be a checker error?
	r :: $run make_point()
	println(r.str())
	assert r == 11
}
