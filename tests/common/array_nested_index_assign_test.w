fn test_array_nested_index_assign() {
	m := [[1, 2], [3, 4]]
	m[0][1] = 99
	m[1][0] = 77
	assert m[0][0] == 1
	assert m[0][1] == 99
	assert m[1][0] == 77
	assert m[1][1] == 4

	i :: 1
	j :: 1
	m[i][j] = m[0][0] + m[1][0]
	assert m[1][1] == 78

	a := [[[1, 2]]]
	a[0][0][1] = 42
	assert a[0][0][0] == 1
	assert a[0][0][1] == 42

	f := [2][2]int{}
	f[0][1] = 5
	f[1][0] = 6
	assert f[0][0] == 0
	assert f[0][1] == 5
	assert f[1][0] == 6

	g := [[2]int{10, 20}, [2]int{30, 40}]
	g[0][1] = 99
	assert g[0][0] == 10
	assert g[0][1] == 99
	assert g[1][0] == 30
}
