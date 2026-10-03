struct Point {
	x f32
	y f64
	z u8
}

union Mix {
	i i64
	b u8
}

struct AlignF64 {
	c char
	x f64
}

struct Outer {
	p    Point
	tail u8
}

fn off_y(v $T) int {
	return $offsetof(T.y)
}

fn test_comptime_offsetof() {
	assert $offsetof(Point.x) == 0
	assert $offsetof(Point.y) == 8
	assert $offsetof(Point.z) == 16
	assert $offsetof(Mix.i) == 0
	assert $offsetof(Mix.b) == 0
	assert $offsetof(AlignF64.x) == 8
	assert $offsetof(Outer.tail) == 24

	assert $offsetof(Point.y) + $sizeof(f64) == 16
	p := Point{}
	assert off_y(p) == 8
}
