fn test_fixed_array_of_dynamic_array() {
	a :: [2][]int{}
	assert a.len == 2
	assert a[0].len == 0
	assert a[1].len == 0

	b :: [2][]int{[1, 2], [3, 4]}
	assert b[0].len == 2
	assert b[0][1] == 2
	assert b[1][0] == 3

	c := [2][]int{}
	c[0] = [10, 20]
	c[0][1] = 99
	assert c[0][0] == 10
	assert c[0][1] == 99
}
