fn test_untyped_int_literal_arith_fit() {
	b := u8(200)
	assert b + 55 == 255
	assert b + 56 == 0
	assert b << 9 == 0
	assert 255 - b == 55
	assert b & 240 == 192
	high :u64: 1 << 63
	assert high + 9223372036854775808 == 0
	assert high - 1 == 9223372036854775807
	assert high | 9223372036854775807 == 18446744073709551615
	println('${b + 55} ${high - 1}')
}
