$import mem
$import hash.crc

fn baked(al mem.Allocator) ! {
	assert crc.crc16_bytes([]u8{}) == u16(0)

	a :: '123456789'
	assert crc.crc16(&u8(a.str), int(a.len)) == u16(0xBB3D)

	b :: 'a'
	assert crc.crc16(&u8(b.str), int(b.len)) == u16(0xE8C1)

	c :: 'The quick brown fox jumps over the lazy dog'
	assert crc.crc16(&u8(c.str), int(c.len)) == u16(0xFCDF)

	buf := []u8{len: 1000, @allocator: al}
	for i in 0..1000 {
		buf[i] = u8(i * 7)
	}
	full :: crc.crc16_bytes(buf)

	p :: &u8(buf.data)
	acc := crc.crc16_begin()
	acc = crc.crc16_update(acc, p, 3)
	acc = crc.crc16_update(acc, p + 3, 500)
	acc = crc.crc16_update(acc, p + 503, 497)
	assert crc.crc16_end(acc) == full

	assert crc.crc16_string('123456789') == u16(0xBB3D)
	assert crc.crc16_string('') == u16(0)
	assert crc.crc16_string(c) == crc.crc16(&u8(c.str), int(c.len))

	buf.free()
}

fn generated_matches_baked(al mem.Allocator) ! {
	t0 :: crc.crc16_table(crc.c_poly_arc)
	assert t0[0] == u16(0)
	assert t0[1] == u16(0xC0C1)
	assert t0[255] == u16(0x4040)

	c := crc.new_crc16(crc.c_poly_arc, al)!
	for i in 0..crc.c_crc16_table_len {
		e :: c.table_entry(i)!
		assert e == t0[i]
	}

	oob := false
	c.table_entry(crc.c_crc16_table_len) or { oob = true }
	assert oob
	oob = false
	c.table_entry(-1) or { oob = true }
	assert oob

	c.free()
}

fn custom_polynomials(al mem.Allocator) ! {
	data := []u8{len: 1000, @allocator: al}
	for i in 0..1000 {
		data[i] = u8((i * 7) % 251)
	}

	arc := crc.new_crc16(crc.c_poly_arc, al)!
	assert arc.polynomial() == crc.c_poly_arc
	assert arc.checksum_string('123456789') == u16(0xBB3D)
	assert arc.checksum(data) == crc.crc16_bytes(data)
	assert arc.checksum(data) == u16(0xEFAC)
	assert arc.checksum([]u8{}) == u16(0)

	ker := crc.new_crc16(crc.c_poly_kermit, al)!
	assert ker.checksum_string('123456789') == u16(0x2189)
	assert ker.checksum_string('') == u16(0)
	assert ker.checksum(data) == u16(0x7DD9)

	assert ker.checksum(data) != arc.checksum(data)

	p :: &u8(data.data)
	acc := ker.begin()
	acc = ker.update(acc, p, 7)
	acc = ker.update(acc, p + 7, 993)
	assert ker.end(acc) == ker.checksum(data)

	ker.generate_table(crc.c_poly_arc)
	assert ker.polynomial() == crc.c_poly_arc
	assert ker.checksum_string('123456789') == u16(0xBB3D)

	arc.free()
	ker.free()
	data.free()
}

// TODO: convert to W `_test.w` once we support it :)
fn main() {
	al := mem.default_allocator()
	baked(al) or { panic(err.msg()) }
	generated_matches_baked(al) or { panic(err.msg()) }
	custom_polynomials(al) or { panic(err.msg()) }
}
