fn test_string_hex_escape_followed_by_hex_digit() {
	s :: '\xda\x46\x05\x45\x0f\x21\x00\x39\xbeE'
	assert s.len == 10
	assert s[0] == u8(0xda)
	assert s[1] == u8(0x46)
	assert s[2] == u8(0x05)
	assert s[3] == u8(0x45)
	assert s[4] == u8(0x0f)
	assert s[5] == u8(0x21)
	assert s[6] == u8(0x00)
	assert s[7] == u8(0x39)
	assert s[8] == u8(0xbe)
	assert s[9] == u8(`E`)
}
