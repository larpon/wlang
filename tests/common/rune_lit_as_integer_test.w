fn byte_of(c u8) u8 {
	return c
}

fn digit_of(c u8) ?u8 {
	return c - `0`
}

fn test_rune_lit_as_integer_keeps_integer_type() {
	assert byte_of(`4`) << 4 == u8(64)
	b :u8= `4`
	assert b << 4 == u8(64)
	assert b + `0` == u8(100)
	high := digit_of(`4`) or { 0 }
	assert high << 4 == u8(64)
}

fn test_rune_bitwise_ops() {
	r := `4`
	assert u32(r << 4) == 832
	assert u32(r | `@`) == 0x74
	assert u32(r & 0xf) == 4
	assert u32(r ^ `4`) == 0
	assert u32(r >> 1) == 26
	assert u32(~r) == 0xffffffcb
}
