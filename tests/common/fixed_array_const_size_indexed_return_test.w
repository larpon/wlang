n :: 6

fn pick(row int) u8 {
	cr :: [n]u8{10, 20, 30, 40, 50, 60}
	return cr[row]
}

fn test_fixed_array_const_size_indexed_return() {
	assert pick(0) == u8(10)
	assert pick(5) == u8(60)
}
