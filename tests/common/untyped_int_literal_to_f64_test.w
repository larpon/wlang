fn add(a f64, b f64) f64 {
	return a + b
}

struct Point {
	x f64
	y f64
}

union Num {
	f f64
	i i64
}

fn test_untyped_int_literal_to_f64() {
	assert add(40, 2) == 42.0

	x :f64: 5
	assert x == 5.0

	y :f64: 5 + 3
	assert y == 8.0

	p :: Point{x: 1, y: 2}
	assert p.x == 1.0
	assert p.y == 2.0

	n :: Num{f: 3}
	assert n.f == 3.0
}
