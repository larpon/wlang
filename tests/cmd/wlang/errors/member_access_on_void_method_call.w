struct Point {
	x int
}

fn (p &Point) touch() {
	println(p.x)
}

fn main() {
	p := Point{x: 1}
	println(p.touch().x)
}
