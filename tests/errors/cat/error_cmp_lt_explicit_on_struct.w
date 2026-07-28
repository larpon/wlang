$import cmp

struct Point {
	x int
}

fn main() {
	a := Point{x: 1}
	b := Point{x: 2}
	assert cmp.lt(a, b)
}
