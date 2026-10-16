c_len :: 4
c_rows :: 2
c_cols :: 3

fn bytes() [c_len]u8 {
	out := [c_len]u8{}
	for i := 0; i < c_len; i++ {
		out[i] = u8(i * 3)
	}
	return out
}

fn ints() [3]int {
	out :[3]int= [1, 2, 3]
	out[1] = 42
	return out
}

fn floats() [2]f32 {
	out :[2]f32: [0.5, 1.5]
	return out
}

fn flags() [2]bool {
	out :[2]bool: [true, false]
	return out
}

fn grid() [c_rows * c_cols]u8 {
	out := [c_rows * c_cols]u8{}
	out[5] = u8(9)
	return out
}

baked_bytes :: $run bytes()
baked_ints :: $run ints()
hinted_floats :[2]f32: $run floats()
baked_flags :: $run flags()
baked_grid :: $run grid()

fn test_comptime_run_fixed_array() {
	assert baked_bytes.len == c_len
	assert baked_bytes[0] == u8(0)
	assert baked_bytes[3] == u8(9)

	assert baked_ints[1] == 42
	assert hinted_floats[1] == f32(1.5)
	assert baked_flags[0]
	assert !baked_flags[1]

	assert baked_grid.len == 6
	assert baked_grid[5] == u8(9)

	local :: $run ints()
	assert local[2] == 3
}
