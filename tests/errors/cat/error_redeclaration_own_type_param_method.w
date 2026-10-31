struct Point {
	x int
}

fn (p &Point) pick(v $T) $T {
	return v
}

fn (p &Point) pick(v $T) $T {
	return v
}

fn main() {
	p := Point{x: 1}
	println(p.pick(2))
}
