fn half(x f64) f64 {
	return x / 2
}

fn test_constant_shift_in_float_context() {
	assert f32(1 << 11) == 2048.0
	assert f64(-16 >> 2) == -4.0
	a :f32= 1 << 3
	assert a == 8.0
	assert half(1 << 3) == 4.0
}

fn test_typed_shift_in_float_context() {
	e := 11
	assert f32(int(1) << e) == 2048.0
	assert f64(int(4) >> e) == 0.0
	assert f64((int(1) << 6) - 1) == 63.0
	b := f32(0.5)
	assert b + (int(1) << 3) == 8.5
	assert half(int(1) << 3) == 4.0
}
