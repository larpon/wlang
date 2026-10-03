fn test_array_init_nested() {
	a := [][]int{len: 2, init: [9, 8, 7]}
	assert a.len == 2
	assert a[0].len == 3
	assert a[0][0] == 9
	assert a[0][1] == 8
	assert a[1][2] == 7

	d := [][]int{len: 2}
	assert d.len == 2
	assert d[0].len == 0
	d[0] << 1
	d[0] << 2
	assert d[0].len == 2
	assert d[0][1] == 2
}
