$import strings
$import mem

fn test_builder_content() {
	al := mem.default_allocator()
	b := strings.new_builder(16, al)
	b.write_string('hello')
	b.write_byte(u8(32)) // space
	b.write_string('world')
	s := b.clone(al)
	assert s.len == u32(11)
	assert s == 'hello world'
}
