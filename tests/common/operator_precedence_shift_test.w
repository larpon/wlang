fn shift_vs_or() {
	assert 1 << 4 | 1 == 17
	assert 1 | 4 << 1 == 9
	assert 1 << 4 ^ 1 == 17
	assert 0xF0 >> 4 | 0x10 == 0x1F
}

fn shift_vs_sum() {
	assert 1 << 2 + 1 == 5
	assert 1 + 1 << 2 == 5
	assert 8 >> 2 - 1 == 1
}

fn shift_vs_product() {
	assert 1 << 2 * 3 == 12
	assert 2 * 1 << 3 == 16
	assert 0xFF & 0x0F << 4 == 0xF0
}

fn utf8_shape() {
	b0 :: u32(0xE3)
	b1 :: u32(0x81)
	b2 :: u32(0x82)
	cp :: (b0 & u32(0x0F)) << u32(12) | (b1 & u32(0x3F)) << u32(6) | (b2 & u32(0x3F))
	assert cp == u32(0x3042) // 'あ'
}

fn test_operator_precedence_shift() {
	shift_vs_or()
	shift_vs_sum()
	shift_vs_product()
	utf8_shape()
	println('ok')
}
