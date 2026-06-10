fn main() {
	m := [[1, 2], [3, 4]]
	m[0][1] = 99
	m[1][0] = 77
	assert m[0][0] == 1
	assert m[0][1] == 99
	assert m[1][0] == 77
	assert m[1][1] == 4

	// computed indices
	i := 1
	j := 1
	m[i][j] = m[0][0] + m[1][0]
	assert m[1][1] == 78

	// three levels deep
	a := [[[1, 2]]]
	a[0][0][1] = 42
	assert a[0][0][0] == 1
	assert a[0][0][1] == 42
}
