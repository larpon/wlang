fn as_u8(v u8) u8 {
	return v
}

fn as_i8(v i8) i8 {
	return v
}

fn as_u16(v u16) u16 {
	return v
}

fn as_f32(v f32) f32 {
	return v
}

fn test_numeric_type_promotion_non_pointer() {
	// TODO: some of these are not necessarily correct, and should maybe error, fix/check when cast work

	// u8 + int
	a :: as_u8(10) + 100
	assert a == 110

	// u8 + u8
	b :: as_u8(7) + as_u8(3)
	assert b == 10

	// u8 * int
	c :: as_u8(5) * 6
	assert c == 30

	// int - u8
	d :: 50 - as_u8(8)
	assert d == 42

	// u8 > int comparison
	assert as_u8(20) > 10
	assert as_u8(1) < 100

	// i8 + int
	e :: as_i8(3) + 7
	assert e == 10

	// u16 + int
	f :: as_u16(1000) + 24
	assert f == 1024

	// u8 + f32
	g :: as_u8(2) + as_f32(0.5)
	assert g > 2.0
	assert g < 3.0

	// f32 * int
	h :: as_f32(3.0) * 10
	assert h > 29.0
	assert h < 31.0

	// u8 % int
	i :: as_u8(17) % 5
	assert i == 2
}
