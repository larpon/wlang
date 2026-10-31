fn test_for_increment_array_literal() {
	step := 1
	n := 0
	for i := 0; i < 10; i += [step, 0][0] {
		step = 5
		n++
	}
	assert n == 2
}

fn test_for_increment_array_literal_with_continue() {
	sum := 0
	for i := 0; i < 6; i += [1, 2][i % 2] {
		if i == 3 {
			continue
		}
		sum += i
	}
	assert sum == 0 + 1 + 5
}
