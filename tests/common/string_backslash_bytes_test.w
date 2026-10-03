fn test_string_backslash_bytes() {
	// `C:` `\` `new`
	a :: 'C:\\new'
	assert a.len == u32(6)
	p :: &u8(a.str)
	assert p[2] == u8(92) // `\`
	assert p[3] == u8(110) // `n`

	b :: '\x5C\x6E'
	assert b.len == u32(2)
	q :: &u8(b.str)
	assert q[0] == u8(92)
	assert q[1] == u8(110)

	for pair in ['\\n', '\\t', '\\r', '\\\\', '\\0', '\\"'] {
		assert pair.len == u32(2)
		r :: &u8(pair.str)
		assert r[0] == u8(92)
	}

	c :: 'a\nb'
	assert c.len == u32(3)
	assert (&u8(c.str))[1] == u8(10)

	d :: '\x00\x00\x41'
	assert d.len == u32(3)
	assert (&u8(d.str))[2] == u8(65)

	assert `\n` == rune(10)
	assert `\t` == rune(9)
	assert `\\` == rune(92)
	assert `\0` == rune(0)
	assert `A` == rune(65)

	e :: 'a\nb\nc'
	nl := 0
	for k in 0..int(e.len) {
		if (&u8(e.str))[k] == u8(10) {
			nl++
		}
	}
	assert nl == 2
}
