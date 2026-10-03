fn test_fixed_array_copy_assignment() {
	a := [5]int{10, 20, 30, 40, 50}
	b := a
	assert b.len == 5
	assert b[0] == 10
	assert b[1] == 20
	assert b[2] == 30
	assert b[3] == 40
	assert b[4] == 50

	// Original `a` is unchanged
	assert a[0] == 10
	assert a[4] == 50
}
