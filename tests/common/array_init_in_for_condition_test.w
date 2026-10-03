calls := 0

fn g(n int) int {
	calls = calls + 1
	return n
}

fn test_array_init_in_for_condition() {
	i := 0
	for [i, 9][0] < 3 {
		i = i + 1
	}
	assert i == 3

	n := 0
	for [g(n), 9][0] < 3 {
		n = n + 1
	}
	assert n == 3
	assert calls == 4

	cont_sum := 0
	for j := 0; j < [1, 2, 3].len; j = j + 1 {
		if j == 1 {
			continue
		}
		cont_sum = cont_sum + j
	}
	assert cont_sum == 2

	total := 0
	for k := [7].len; k < [1, 2, 3].len; k = k + 1 {
		total = total + k
	}
	assert total == 3

	sum := 0
	for x in [1].len..[1, 2, 3].len {
		sum = sum + x
	}
	assert sum == 3

	last := 0
	for last < [9, 9].len {
		last = last + 1
		if last == 1 {
			break
		}
	}
	assert last == 1
	println('for prelude ok')
}
