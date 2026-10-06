$import mem

fn test_pointer_read_through_typed_pointer() {
	p := mem.malloc(32)
	b := &u8(p)
	for i := 0; i < 16; i++ {
		b[i] = u8(0)
	}

	v := &i16(p)
	v[1] = i16(1000)
	assert b[2] == u8(232)
	assert b[3] == u8(3)
	assert v[1] == i16(1000)
	assert '${v[1]}' == '1000'

	w := &u32(p)
	w[2] = u32(4000000000)
	assert w[2] == u32(4000000000)
	assert '${w[2]}' == '4000000000'

	f := &f64(p)
	f[1] = 2.5
	assert f[1] == 2.5

	assert b[2] == u8(232)
	mem.free(p)
}
