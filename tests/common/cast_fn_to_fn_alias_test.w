alias NumberFn = fn (n int) int

fn twice(n int) int {
	return n * 2
}

fn apply(f NumberFn, n int) int {
	return f(n)
}

fn test_cast_fn_to_fn_alias() {
	f := NumberFn(twice)
	assert f(21) == 42
	assert apply(NumberFn(twice), 5) == 10
}
