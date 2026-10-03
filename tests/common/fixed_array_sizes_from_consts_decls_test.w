c_len :: 5
c_w :: 2
c_h :: 3

top :[c_len]u8: [1, 2, 3, 4, 5]
top_init :: [c_len]u8{}

fn takes(a [c_len]u8) int {
	return int(a[4])
}

fn returns_hinted() [c_len]u8 {
	out :[c_len]u8: [0, 0, 0, 0, 0]
	out[0] = u8(7)
	return out
}

fn returns_init() [c_w * c_h]u8 {
	out := [c_w * c_h]u8{}
	out[5] = u8(9)
	return out
}

fn test_fixed_array_sizes_from_consts_decls() {
	assert top[4] == u8(5)
	assert top_init[0] == u8(0)
	assert takes(top) == 5
	assert returns_hinted()[0] == u8(7)
	grid :: returns_init()
	assert grid.len == 6
	assert grid[5] == u8(9)
}
