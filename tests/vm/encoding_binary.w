$import encoding.binary

fn reads() {
	b :: [u8(0x12), 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0, 0x01]

	assert binary.read_le_u16(b, 0) == u16(0x3412)
	assert binary.read_be_u16(b, 0) == u16(0x1234)
	assert binary.read_le_u16(b, 3) == u16(0x9a78)
	assert binary.read_be_u16(b, 3) == u16(0x789a)

	assert binary.read_le_u32(b, 0) == u32(0x78563412)
	assert binary.read_be_u32(b, 0) == u32(0x12345678)
	assert binary.read_le_u32(b, 1) == u32(0x9a785634)
	assert binary.read_be_u32(b, 1) == u32(0x3456789a)

	assert binary.read_le_u64(b, 0) == u64(0xf0debc9a78563412)
	assert binary.read_be_u64(b, 0) == u64(0x123456789abcdef0)
	assert binary.read_le_u64(b, 1) == u64(0x01f0debc9a785634)
	assert binary.read_be_u64(b, 1) == u64(0x3456789abcdef001)
}

fn writes() {
	b := []u8{len: 9}

	binary.write_le_u16(b, 0, u16(0x1234))
	assert b[0] == u8(0x34)
	assert b[1] == u8(0x12)
	binary.write_be_u16(b, 1, u16(0x1234))
	assert b[1] == u8(0x12)
	assert b[2] == u8(0x34)

	binary.write_le_u32(b, 0, u32(0xcafebabe))
	assert b[0] == u8(0xbe)
	assert b[3] == u8(0xca)
	binary.write_be_u32(b, 0, u32(0xcafebabe))
	assert b[0] == u8(0xca)
	assert b[3] == u8(0xbe)

	binary.write_le_u64(b, 1, u64(0x123456789abcdef0))
	assert b[1] == u8(0xf0)
	assert b[8] == u8(0x12)
	binary.write_be_u64(b, 1, u64(0x123456789abcdef0))
	assert b[1] == u8(0x12)
	assert b[8] == u8(0xf0)
}

fn write_read() {
	b := []u8{len: 12}
	binary.write_le_u16(b, 3, u16(0xffee))
	assert binary.read_le_u16(b, 3) == u16(0xffee)
	binary.write_be_u16(b, 3, u16(0xffee))
	assert binary.read_be_u16(b, 3) == u16(0xffee)
	binary.write_le_u32(b, 3, u32(0xffeeddcc))
	assert binary.read_le_u32(b, 3) == u32(0xffeeddcc)
	binary.write_be_u32(b, 3, u32(0xffeeddcc))
	assert binary.read_be_u32(b, 3) == u32(0xffeeddcc)
	binary.write_le_u64(b, 3, u64(0xffeeddccbbaa9988))
	assert binary.read_le_u64(b, 3) == u64(0xffeeddccbbaa9988)
	binary.write_be_u64(b, 3, u64(0xffeeddccbbaa9988))
	assert binary.read_be_u64(b, 3) == u64(0xffeeddccbbaa9988)
}

fn ptr() {
	b := [u8(0x12), 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0, 0x01]
	p :: &u8(b.data)

	assert binary.read_le_u16_ptr(p, 0) == binary.read_le_u16(b, 0)
	assert binary.read_be_u16_ptr(p, 3) == binary.read_be_u16(b, 3)
	assert binary.read_le_u32_ptr(p, 1) == binary.read_le_u32(b, 1)
	assert binary.read_be_u32_ptr(p, 1) == binary.read_be_u32(b, 1)
	assert binary.read_le_u64_ptr(p, 0) == u64(0xf0debc9a78563412)
	assert binary.read_be_u64_ptr(p, 1) == u64(0x3456789abcdef001)

	binary.write_le_u16_ptr(p, 0, u16(0xffee))
	assert binary.read_le_u16(b, 0) == u16(0xffee)
	binary.write_be_u16_ptr(p, 0, u16(0xffee))
	assert binary.read_be_u16(b, 0) == u16(0xffee)
	binary.write_le_u32_ptr(p, 2, u32(0xffeeddcc))
	assert binary.read_le_u32(b, 2) == u32(0xffeeddcc)
	binary.write_be_u32_ptr(p, 2, u32(0xffeeddcc))
	assert binary.read_be_u32(b, 2) == u32(0xffeeddcc)
	binary.write_le_u64_ptr(p, 1, u64(0xffeeddccbbaa9988))
	assert binary.read_le_u64(b, 1) == u64(0xffeeddccbbaa9988)
	binary.write_be_u64_ptr(p, 1, u64(0xffeeddccbbaa9988))
	assert binary.read_be_u64(b, 1) == u64(0xffeeddccbbaa9988)
}

// TODO: turn into a W _test.w
fn main() {
	reads()
	writes()
	write_read()
	ptr()
}
