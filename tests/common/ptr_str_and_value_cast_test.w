$import mem

fn test_ptr_str_and_value_cast() {
	p := mem.malloc(8)

	a := u64(p)
	b := u64(p)
	assert a == b
	assert a - b == u64(0)

	d := isize(p + 8) - isize(p)
	assert d == isize(8)

	s := ptr_str(p)
	assert s.len > u32(0)

	q := &u8(p)
	q[0] = 65
	assert q[0] == u8(65)

	mem.free(p)
	println('ok')
}
