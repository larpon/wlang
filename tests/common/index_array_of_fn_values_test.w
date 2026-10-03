fn work(a int, b int) int {
	return a + b
}

fn twice(a int, b int) int {
	return (a + b) * 2
}

fn test_index_array_of_fn_values() {
	fns := [work, twice]
	assert fns[0](4, 5) == 9
	assert fns[1](4, 5) == 18
	fns << work
	assert fns.len == 3
	assert fns[2](1, 1) == 2

	f :: fns[1]
	assert f(3, 3) == 12
	println('ok')
}
