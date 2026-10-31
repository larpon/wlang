fn test_cast_of_float_expr_with_if_to_int() {
	v := f64(-2.5)
	neg := v < 0.0
	assert i64((if neg { -v } else { v }) * 2.0 + 0.5) == 5
	assert i64(if neg { -v } else { v }) == 2
	assert i64(v * 2.0) == -5
}

fn test_cast_of_untyped_const_takes_the_target_type() {
	assert i64(1 << 40) == 1099511627776
	assert u8(`a`) == 97
	assert i64(-(1 << 40) + 1) == -1099511627775
}
