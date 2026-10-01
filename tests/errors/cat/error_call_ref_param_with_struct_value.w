struct Point {
	x int
}

fn move_right(p &Point) {
	p.x++
}

fn main() {
	pt := Point{}
	move_right(pt)
}
