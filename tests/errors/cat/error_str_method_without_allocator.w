struct Point {
	x int
}

fn (p &Point) str() string {
	return 'point'
}

fn main() {
	p := Point{}
	println(p)
}
