$import './test_modules/mutrecmod' as mutrec

// same fn names as the module
fn is_even(n int) bool {
	return n == 42
}

fn is_odd(n int) bool {
	return n == 43
}

fn test_mutual_recursion_module_free_fns() {
	assert mutrec.count_down(9) == 0
	assert mutrec.is_even(6)
	assert !mutrec.is_even(7)
	assert mutrec.count_down(0) == 0

	assert is_even(42)
	assert !is_even(6)
	assert is_odd(43)
	println('ok')
}
