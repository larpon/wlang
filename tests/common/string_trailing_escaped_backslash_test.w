fn test_string_trailing_escaped_backslash() {
	a :: 'x\\'
	assert a.len == u32(2)
	b :: '\\'
	assert b.len == u32(1)
	r :: `\\`
	assert r == rune(92)
	c :: 'after'
	assert c.len == u32(5)
	println('ok')
}
