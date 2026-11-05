fn test_array_elem_wider_than_pushed_value() {
	xs := []i64{}
	xs << 9
	xs[0] = 5
	assert xs[0] == 5

	n :: int(7)
	ys := []i64{}
	ys << n
	assert ys[0] == 7

	zs := []i64{}
	zs << 1
	zs[0] = n
	assert zs[0] == 7

	us := []u64{}
	us << 9
	us[0] = 5
	assert us[0] == 5

	fs := []f64{}
	fs << 1.5
	fs[0] = 2
	assert fs[0] == 2.0

	nested := [][]i64{}
	inner := []i64{}
	inner << 1
	nested << inner
	nested[0][0] = 5
	assert nested[0][0] == 5

	nested[0] << n
	assert nested[0][1] == 7

	println('ok')
}
