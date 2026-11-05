fn test_fixed_array_value_copy() {
	a :: [3]int{10, 20, 30}
	b := a
	b[0] = 99
	assert a[0] == 10
	assert b[0] == 99
}
