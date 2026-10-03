fn (fs [5]int) sum() int {
	s := 0
	for v in fs {
		s += v
	}
	return s
}

fn (fs [5]int) make_zero() [5]int {
	return [5]int{}
}

fn test_fixed_array_method_receiver() {
	a := [5]int{1, 2, 3, 4, 5}
	assert a.sum() == 15

	b := a.make_zero()
	assert b.len == 5
	assert b.sum() == 0
}
