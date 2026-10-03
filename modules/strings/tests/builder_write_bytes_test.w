$import strings
$import mem

fn test_builder_write_bytes() {
	al :: mem.default_allocator()
	b := strings.new_builder(4, al)

	data := []u8{}
	data << u8(104) // h
	data << u8(105) // i
	b.write_bytes(data)
	b.write_ptr(&u8(data.data) + 1, 1) // just the `i`
	s :: b.clone(al)
	assert s == 'hii'
	assert s.len == u32(3)

	raw := []u8{}
	raw << u8(1)
	raw << u8(0)
	raw << u8(2)
	b2 := strings.new_builder(2, al)
	b2.write_bytes(raw)
	assert b2.len == 3
	assert b2[0] == u8(1)
	assert b2[1] == u8(0)
	assert b2[2] == u8(2)

	empty := []u8{}
	b2.write_bytes(empty)
	b2.write_ptr(&u8(raw.data), 0)
	b2.write_ptr(&u8(raw.data), -1)
	assert b2.len == 3

	b3 := strings.new_builder(2, al)
	for i := 0; i < 100; i++ {
		b3.write_bytes(raw)
	}
	assert b3.len == 300
	assert b3[297] == u8(1)
	assert b3[298] == u8(0)
	assert b3[299] == u8(2)

	data.free()
	raw.free()
	empty.free()
	b2.free()
	b3.free()
}
