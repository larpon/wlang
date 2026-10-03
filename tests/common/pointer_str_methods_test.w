$import mem

fn show_u8(p &u8) string {
	return p.str()
}

fn show_char(p &char) string {
	return p.str()
}

fn test_pointer_str_methods() {
	raw := mem.malloc(1)
	raw[0] = 7

	addr_void := raw.str()
	assert addr_void.len > u32(0)
	assert addr_void == ptr_str(raw)
	assert show_u8(raw).len > u32(0)
	assert show_char(&char(raw)).len > u32(0)

	assert raw[0].str() == '7'

	b :: u8(200)
	assert b.str() == '200'

	mem.free(raw)
	println('ok')
}
