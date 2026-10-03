$import strings
$import mem

fn test_strings_builder_clone_main() {
	a := mem.default_allocator()
	sb :strings.Builder: []u8{}
	sb.write_string('Hello, ')
	sb.write_string('World!')
	println(sb.len)
	assert sb.len == 13
	s := sb.clone(a)
	println(s.len)
	println(s)
	assert s == 'Hello, World!'
	assert s.len == 13
}
