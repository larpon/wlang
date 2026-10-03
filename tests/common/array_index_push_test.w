fn test_array_index_push() {
	m := [[1, 2], [3, 4]]
	m[0] << 99
	assert m[0].len == 3
	assert m[0][2] == 99
	assert m[1].len == 2

	f := [2][]int{}
	f[0] << 1
	f[0] << 2
	f[0] << 3
	f[1] << 9
	assert f[0].len == 3
	assert f[0][2] == 3
	assert f[1].len == 1
	assert f[1][0] == 9

	c := [[1], [2]]
	i := 1
	c[i] << 88
	assert c[1].len == 2
	assert c[1][1] == 88
	assert c[0].len == 1

	a := [[[1]]]
	a[0][0] << 2
	assert a[0][0].len == 2
	assert a[0][0][1] == 2
}
