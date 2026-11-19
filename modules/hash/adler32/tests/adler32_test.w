$import hash.adler32

fn test_adler32_known_values() {
	assert adler32.sum_string('') == u32(1)
	assert adler32.sum_string('a') == u32(0x00620062)
	assert adler32.sum_string('Wikipedia') == u32(0x11E60398)
	assert adler32.sum_bytes([]u8{}) == u32(1)
}

fn test_adler32_long_inputs() {
	pattern := []u8{len: 100000}
	for i in 0..pattern.len {
		pattern[i] = u8((i * 7 + i / 251) & 255)
	}
	assert adler32.sum_bytes(pattern) == u32(0xb3ae95bc)
	ones := []u8{len: 70000, init: 255}
	assert adler32.sum_bytes(ones) == u32(0x2a286e81)
	pattern.free()
	ones.free()
}

fn test_adler32_update_in_parts() {
	text := 'the quick brown fox jumps over the lazy dog'
	whole := adler32.sum_string(text)
	first := adler32.update(adler32.c_adler32_begin, text.str, 10)
	both := adler32.update(first, text.str + 10, int(text.len) - 10)
	assert both == whole
}
