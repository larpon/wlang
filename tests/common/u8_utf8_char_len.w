fn main() {
	assert u8(0x41).utf8_char_len() == 1
	assert u8(0x7f).utf8_char_len() == 1
	assert u8(0xc3).utf8_char_len() == 2
	assert u8(0xdf).utf8_char_len() == 2
	assert u8(0xe2).utf8_char_len() == 3
	assert u8(0xef).utf8_char_len() == 3
	assert u8(0xf0).utf8_char_len() == 4
	assert u8(0xf7).utf8_char_len() == 4
	// continuation bytes count as one byte, `0xf8`-`0xff` as four
	assert u8(0x80).utf8_char_len() == 1
	assert u8(0xbf).utf8_char_len() == 1
	assert u8(0xf8).utf8_char_len() == 4
	assert u8(0xff).utf8_char_len() == 4
	s := 'aä€😀'
	assert s.str[0].utf8_char_len() == 1
	assert s.str[1].utf8_char_len() == 2
	assert s.str[3].utf8_char_len() == 3
	assert s.str[6].utf8_char_len() == 4
}
