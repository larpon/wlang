fn give(v $T) !T {
	return v
}

fn same(a $T, b $T) bool {
	return a == b
}

fn double(v $T) T {
	return v + v
}

fn run() ! {
	x := give(i64(5))!
	assert double(x) == i64(10)
	assert same(x, i64(5))
	y := give(2.5)!
	assert same(y, 2.5)
	assert double(y) == 5.0
	inner := give(7)!
	z := give(inner)!
	assert double(z) == 14
}

fn test_poly_call_result_infer() {
	run() or { panic(err.msg()) }
}
