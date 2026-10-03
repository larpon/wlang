fn first(a []int) int {
	return a[0]
}

fn sum(a []int) int {
	s := 0
	for n in a {
		s += n
	}
	return s
}

fn test_fn_array_param() {
	assert first([10, 20, 30]) == 10
	assert sum([1, 2, 3, 4]) == 10
	println(first([10, 20, 30]))
	println(sum([1, 2, 3, 4]))
}
