struct Pt {
	x int
	y int
}

fn mk(v $T) $T {
	return v
}

fn area(p $T) int {
	return p.x * p.y
}

fn comp() int {
	p := mk(Pt{x: 3, y: 4})
	return area(p)
}

c :: $run comp()

fn main() {
	assert c == 12
	assert area(Pt{x: 2, y: 5}) == 10
}
