fn make_u64() u64 {
	return u64(15000)
}

fn make_i64() i64 {
	return i64(-9000000000)
}

fn make_u8() u8 {
	return u8(200)
}

fn make_i32() i32 {
	return i32(-1234567)
}

fn make_u32() u32 {
	return u32(4000000000)
}

fn make_f32() f32 {
	return f32(2.5)
}

fn make_f64() f64 {
	return 3.5
}

fn make_bool() bool {
	return true
}

ticks :: $run make_u64()
neg :: $run make_i64()
small :: $run make_u8()
i32val :: $run make_i32()
u32val :: $run make_u32()
ratio32 :: $run make_f32()
ratio64 :: $run make_f64()
flag :: $run make_bool()

fn test_comptime_run_return_types() {
	assert ticks == u64(15000)
	assert neg == i64(-9000000000)
	assert small == u8(200)
	assert i32val == i32(-1234567)
	assert u32val == u32(4000000000)
	assert ratio32 > f32(2.0)
	assert ratio32 < f32(3.0)
	assert ratio64 == 3.5
	assert flag
}
