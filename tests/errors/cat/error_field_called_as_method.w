struct Point {
	x int
}

fn main() {
	p := Point{
		x: 3
	}
	assert p.x() == 3
}
