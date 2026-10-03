fn test_string_escape_v_f() {
	s := 'a\vb\fc'
	assert s.len == 5
	assert s.at(1) == u8(11)
	assert s.at(3) == u8(12)
	assert '\v' == '\x0b'
	assert '\f' == '\x0c'
	t := 'ffff'.trim_space()
	assert t == 'ffff'
	println('ok')
}
