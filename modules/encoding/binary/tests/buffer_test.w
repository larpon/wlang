$import encoding.binary

fn u8_error(r &binary.Reader) string {
	_ := r.read_u8() or { return err.msg() }
	return ''
}

fn prefixed_error(r &binary.Reader) string {
	_ := r.read_u32_prefixed() or { return err.msg() }
	return ''
}

fn test_writer_little_endian() {
	w := binary.Writer{}
	w.write_u8(0x01)
	w.write_u16(0x0302)
	w.write_u32(0x07060504)
	w.write_u64(0x0f0e0d0c0b0a0908)
	w.write_bytes([u8(0x10), 0x11])
	w.write_string('ab')
	assert w.data == [u8(1), 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, `a`, `b`]
}

fn test_writer_big_endian() {
	w := binary.Writer{
		order: .big
	}
	w.write_u16(0x0102)
	w.write_u32(0x03040506)
	w.write_u64(0x0708090a0b0c0d0e)
	assert w.data == [u8(1), 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14]
}

fn test_writer_u32_prefixes() {
	w := binary.Writer{}
	outer := w.begin_u32_prefix()
	w.write_u32_prefixed([u8(0xaa), 0xbb])
	inner := w.begin_u32_prefix()
	w.end_u32_prefix(inner)
	w.end_u32_prefix(outer)
	assert w.data == [u8(10), 0, 0, 0, 2, 0, 0, 0, 0xaa, 0xbb, 0, 0, 0, 0]

	be := binary.Writer{
		order: .big
	}
	at := be.begin_u32_prefix()
	be.write_string('abc')
	be.end_u32_prefix(at)
	assert be.data == [u8(0), 0, 0, 3, `a`, `b`, `c`]
}

fn test_reader() {
	r := binary.Reader{
		data: [u8(1), 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17]
	}
	assert r.read_u8()! == u8(0x01)
	assert r.read_u16()! == u16(0x0302)
	assert r.read_u32()! == u32(0x07060504)
	assert r.read_u64()! == u64(0x0f0e0d0c0b0a0908)
	assert r.remaining() == 2
	assert r.read_bytes(2)! == [u8(16), 17]
	assert r.is_empty()
	assert u8_error(&r).contains('past the end')

	be := binary.Reader{
		data:  [u8(1), 2, 3, 4, 5, 6, 7]
		order: .big
	}
	be.skip(1)!
	assert be.read_u16()! == u16(0x0203)
	assert be.read_u32()! == u32(0x04050607)
}

fn test_reader_u32_prefixed() {
	r := binary.Reader{
		data: [u8(2), 0, 0, 0, 0xaa, 0xbb, 9, 0, 0, 0, 0xcc]
	}
	assert r.read_u32_prefixed()! == [u8(0xaa), 0xbb]
	assert prefixed_error(&r).contains('past the end')
	assert r.position == 10
	assert u8_error(&r) == ''
	assert r.position == 11
}
