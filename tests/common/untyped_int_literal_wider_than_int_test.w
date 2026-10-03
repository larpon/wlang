fn test_untyped_int_literal_wider_than_int() {
	high :u64: 1 << 63
	assert high == 9223372036854775808
	assert 9223372036854775808 == high
	assert high != 9223372036854775807
	assert high > 9223372036854775807
	assert high == u64(9223372036854775808)
	println('bare=${high == 9223372036854775808} cast=${high == u64(9223372036854775808)}')
}
