fn sum(xs [5]int) int {
	s := 0
	for v in xs {
		s += v
	}
	return s
}

fn make_fa() [5]int {
	return [5]int{}
}

fn test_fixed_array_fn_param_and_return() {
	a := [5]int{1, 2, 3, 4, 5}
	assert sum(a) == 15

	b := make_fa()
	assert b.len == 5
	assert b[0] == 0
	assert b[4] == 0
	assert sum(b) == 0
}
