fn pick(a $T, b $T) $T {
	if a > b {
		return a
	}
	return b
}

fn double(v $T) $T {
	return v + v
}

fn comp() int {
	x := pick(3, 7)
	y :: double(x)
	z := pick.<i64>(i64(2), i64(5))
	return y + int(z)
}

c :: $run comp()
d :: $run pick(20, 30)

fn test_comptime_run_poly_fn() {
	assert c == 19
	assert d == 30
	assert pick(2, 3) == 3
	assert double(4) == 8
	assert pick.<i64>(i64(8), i64(9)) == 9
}
