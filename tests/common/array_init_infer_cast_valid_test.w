fn test_array_init_infer_cast_valid() {
	first_states_type := [u8(200), 80, 255]
	assert first_states_type[0] == 200
	assert first_states_type[2] == 255
	assert first_states_type.len == 3

	n := 300
	from_var := [2]u8{u8(n), 2}
	assert from_var[0] == 44

	from_expr := [2]u8{u8(1) + u8(2), 3}
	assert from_expr[0] == 3

	wider := [2]f64{f32(1.5), 2.0}
	assert wider[0] == 1.5

	runes := [2]u32{u32(`a`), 2}
	assert runes[0] == 97
}
