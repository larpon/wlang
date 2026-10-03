fn conv(v i64) $F {
	return F(v)
}

fn scale(v $T) T {
	return T(2) * v
}

fn test_poly_cast_to_type() {
	assert conv.<int>(i64(5)) == 5
	assert conv.<u8>(i64(255)) == u8(255)
	assert conv.<i64>(i64(9)) == i64(9)
	assert conv.<f64>(i64(3)) == 3.0
	assert conv.<usize>(i64(11)) == usize(11)
	assert scale(21) == 42
	assert scale(2.5) == 5.0
	assert scale(u16(3)) == u16(6)
}
