struct Node {
	v int
}

fn test_sizeof_ref_and_fixed_array_type() {
	assert $sizeof(&Node) == $sizeof(usize)
	assert $sizeof(&&Node) == $sizeof(usize)
	assert $sizeof([2]int) == 2 * $sizeof(int)
	assert $sizeof([3]Node) == 3 * $sizeof(Node)
	assert $sizeof([2][2]u8) == 4
	assert $sizeof(&int) + 1 == $sizeof(usize) + 1

	s :: $sizeof([4]i64)
	assert s == 32
}
