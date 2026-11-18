alias IntFn = fn (x int) int

fn twice(x int) int {
	return x * 2
}

fn square(x int) int {
	return x * x
}

fn pick(i int) IntFn {
	fns := [2]IntFn{twice, square}
	return fns[i]
}

fn test_fixed_array_of_fn_values() {
	fns := [2]IntFn{square, twice}
	assert fns[0](3) == 9
	assert fns[1](3) == 6
	assert pick(1)(4) == 16
}
