$import strings
$import mem

fn test_builder_write_i64() {
	b := strings.new_builder(4, mem.default_allocator())
	b.write_i64(0)
	b.write_byte(u8(` `))
	b.write_i64(-42)
	b.write_byte(u8(` `))
	b.write_i64(i64(9223372036854775807))
	b.write_byte(u8(` `))
	b.write_i64(i64(-9223372036854775807) - 1)
	b.write_byte(u8(` `))
	b.write_int(123)
	assert b.str_view() == '0 -42 9223372036854775807 -9223372036854775808 123'
	b.free()
}

fn test_builder_write_hex_u64() {
	b := strings.new_builder(4, mem.default_allocator())
	b.write_hex_u64(u64(0))
	b.write_byte(u8(` `))
	b.write_hex_u64(u64(0xbeef))
	b.write_byte(u8(` `))
	b.write_hex_u64(u64(0xFFFFFFFFFFFFFFFF))
	assert b.str_view() == '0 beef ffffffffffffffff'
	b.free()
}

fn test_builder_str_view() {
	b := strings.new_builder(16, mem.default_allocator())
	assert b.str_view() == ''
	b.write_string('hello')
	view :: b.str_view()
	assert view.len == u32(5)
	assert view == 'hello'
	b.clear()
	assert b.str_view() == ''
	b.free()
}

fn test_builder_reserve() {
	b := strings.new_builder(4, mem.default_allocator())
	b.write_string('ab')
	assert !b.reserve(strings.c_builder_cap_max)
	assert !b.reserve(-1)
	assert b.str_view() == 'ab'
	assert b.reserve(100)
	assert b.cap >= 102
	assert b.str_view() == 'ab'
	b.free()
}
