$load './loaded_const_sized_fixed_array.w'

fn test_load_const_sized_fixed_array() {
	b :: loaded_buf()
	assert b.len == 4
	assert b[3] == u8(9)

	g :: loaded_grid()
	assert g.len == 6
	assert g[5] == u8(7)
}
