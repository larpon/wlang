fn test_array_literal_element_width() {
	a := [u64(1), 2, 3]
	assert a[0] == u64(1)
	assert a[1] == u64(2)
	assert a[2] == u64(3)

	big := [u64(0x1122334455667788), 1, 0xFFFFFFFFFF]
	assert big[1] == u64(1)
	assert big[2] == u64(0xFFFFFFFFFF)

	s := [u16(7), 8, 9]
	assert s[1] == u16(8)
	assert s[2] == u16(9)

	b := [u8(1), 2, 255]
	assert b[2] == u8(255)

	i := [i64(-1), -2, -3]
	assert i[1] == i64(-2)
	assert i[2] == i64(-3)

	f := [f64(1.5), 2, 3]
	assert f[1] == f64(2)

	c :: [u64(10), 20, 30]
	assert c[2] == u64(30)

	fx :: [3]u64{}
	assert fx[0] == u64(0)

	a.free()
	big.free()
	s.free()
	b.free()
	i.free()
	f.free()
}
