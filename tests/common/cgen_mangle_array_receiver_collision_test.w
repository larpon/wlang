// Test that a cgen mangled method name does not collide with a user defined function.
// NOTE: this test is outdated the second the internal mangling changes, but is better than nothing
fn (a []int) total() int {
	return a.len
}

fn __int_total(x int) int {
	return x + 100
}

fn test_array_method_and_fn_with_same_mangled_name() {
	a := [1, 2, 3]
	assert a.total() == 3
	assert __int_total(1) == 101
}
