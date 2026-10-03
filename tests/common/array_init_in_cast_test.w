fn first_or(b []u8) u8 {
	return b[0] or { `\0` }
}

fn first(b []int) int {
	return b[0]
}

fn test_array_init_in_cast() {
	assert int(first_or([u8(7), 8, 9])) == 7
	assert int(first([1, 2, 3])) == 1
	assert int([1, 2, 3][1]) == 2
	assert i64(u32([5, 6][0])) == 5

	a := []int{cap: 4}
	a << 7
	a << 8
	assert i64(a.pop()) == 8
	assert i64(u32(a.pop())) == 7
	a << 9
	assert i64(a.pop()) + 1 == 10
}
