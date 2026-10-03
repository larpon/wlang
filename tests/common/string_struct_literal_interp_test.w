$import mem

fn test_string_struct_literal_interp() {
	al := mem.default_allocator()
	buf := []u8{cap: 4, @allocator: al}
	buf << `h`
	buf << `i`
	s := string{str: &u8(buf.data), len: u32(buf.len)}
	assert s.len == 2
	t := 'x=${s}'
	assert t == 'x=hi'
	assert '${s}!' == 'hi!'
	println(t)
}
