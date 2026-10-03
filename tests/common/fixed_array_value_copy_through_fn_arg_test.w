fn mutate_value(fa [3]int) {
	fa[0] = 99
}

fn test_fixed_array_value_copy_through_fn_arg() {
	a := [3]int{10, 20, 30}
	mutate_value(a)
	assert a[0] == 10
	assert a[1] == 20
	assert a[2] == 30
}
