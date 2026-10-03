fn take_u8(v u8) u8 {
	return v
}

fn ret_i16() i16 {
	return -300
}

struct DefaultU8Field {
	n u8 = 200
}

struct Init {
	n i16
}

fn test_literal_target_type() {
	a :u8: 200
	assert a + a == u8(144)

	b :i16: 30000
	assert b + b == i16(-5536)

	c := u8(0)
	c = 250
	assert c + c == u8(244)

	ini :: Init{
		n: -300
	}
	assert ini.n == i16(-300)

	h :: DefaultU8Field{}
	assert h.n + h.n == u8(144)

	assert take_u8(9) == u8(9)
	assert ret_i16() == i16(-300)

	u :: 200
	assert u + u == 400

	// This should match C and Go behavior:
	sum :f32: 16777217.0 + 1.0
	// Whereas `f32(16777217) + f32(1)` yields 16777216 instead of 16777218...
	assert sum == f32(16777218.0)
}
