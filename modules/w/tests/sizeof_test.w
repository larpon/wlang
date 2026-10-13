fn test_sizeof_primitive_values() {
	assert $sizeof(int) == 4
	assert $sizeof(u8) == 1
	assert $sizeof(u16) == 2
	assert $sizeof(u32) == 4
	assert $sizeof(u64) == 8
	assert $sizeof(i8) == 1
	assert $sizeof(i16) == 2
	assert $sizeof(i32) == 4
	assert $sizeof(i64) == 8
	assert $sizeof(f32) == 4
	assert $sizeof(f64) == 8
	assert $sizeof(bool) == 1
	assert $sizeof(&void) == $sizeof(usize)
	assert $sizeof(usize) == $sizeof(isize)
	assert $sizeof(&void) == 4 || $sizeof(&void) == 8
}

fn test_sizeof_in_expressions() {
	assert $sizeof(int) + $sizeof(u8) == 5
	assert $sizeof(f64) * 2 == 16
}

fn test_sizeof_in_declaration() {
	sz := $sizeof(f64)
	assert sz == 8
}
