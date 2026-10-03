fn sum(xs ...int) int {
	t := 0
	for x in xs {
		t = t + x
	}
	return t
}

fn tagged(tag int, xs ...int) int {
	t := tag
	for x in xs {
		t = t + x
	}
	return t
}

fn between(xs ...int, last int) int {
	s := last
	for x in xs {
		s = s + x
	}
	return s
}

fn count(xs ...int) int {
	return xs.len
}

fn ftotal(xs ...f64) f64 {
	t := 0.0
	for x in xs {
		t = t + x
	}
	return t
}

fn test_variadic_fn() {
	assert sum(1, 2, 3) == 6
	assert sum(10) == 10
	assert sum() == 0
	assert tagged(100, 1, 2, 3) == 106
	assert between(1, 2, 3, 1000) == 1006
	assert count(1, 2, 3, 4) == 4
	assert count() == 0
	assert sum(1, u8(3), i16(4), 2) == 10
	assert ftotal(1.5, 2.5) == 4.0
	assert ftotal(1, 2) == 3.0
	println('ok')
}
