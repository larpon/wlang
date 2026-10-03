$import mem

fn test_cast_int_expr_to_pointer() {
	buf := &u8(mem.malloc(usize(16)))
	buf[8] = u8(42)
	buf[9] = u8(43)
	p :&u8: &void(usize(buf) + usize(8))
	assert p[0] == u8(42)
	assert p[1] == u8(43)
	q := &u8(usize(buf) + usize(9))
	assert q[0] == u8(43)
	off := 8
	r :&u8: &void(usize(buf) + usize(off))
	assert r[0] == u8(42)
	zero :&u8: &void(usize(0))
	assert zero == nil
	mem.free(&void(buf))
}
