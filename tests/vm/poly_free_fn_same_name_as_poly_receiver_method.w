struct Vec2 {
	x int
	y int
}

pub fn sum(p &void) $T {
	return $to.<T>(p)
}

pub fn (v $T) sum() int {
	return v.x + v.y
}

fn main() {
	n := 42
	assert sum.<int>(&n) == 42
	v := Vec2{x: 3, y: 4}
	assert v.sum() == 7
	println('${sum.<int>(&n)} ${v.sum()}')
}
