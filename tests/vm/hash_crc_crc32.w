$import mem
$import hash.crc

fn baked(al mem.Allocator) ! {
	assert crc.crc32_bytes([]u8{}) == u32(0)

	a :: '123456789'
	assert crc.crc32(&u8(a.str), int(a.len)) == u32(0xCBF43926)

	b :: 'a'
	assert crc.crc32(&u8(b.str), int(b.len)) == u32(0xE8B7BE43)

	c :: 'The quick brown fox jumps over the lazy dog'
	assert crc.crc32(&u8(c.str), int(c.len)) == u32(0x414FA339)

	buf := []u8{len: 1000, @allocator: al}
	for i in 0..1000 {
		buf[i] = u8(i * 7)
	}
	full :: crc.crc32_bytes(buf)

	p :: &u8(buf.data)
	acc := crc.crc32_begin()
	acc = crc.crc32_update(acc, p, 3)
	acc = crc.crc32_update(acc, p + 3, 500)
	acc = crc.crc32_update(acc, p + 503, 497)
	assert crc.crc32_end(acc) == full

	assert crc.crc32_string('123456789') == u32(0xCBF43926)
	assert crc.crc32_string('') == u32(0)
	assert crc.crc32_string(c) == crc.crc32(&u8(c.str), int(c.len))

	buf.free()
}

fn generated_matches_baked(al mem.Allocator) ! {
	t0 :: crc.crc32_table(crc.c_poly_ieee)
	assert t0[0] == u32(0)
	assert t0[1] == u32(0x77073096)
	assert t0[255] == u32(0x2D02EF8D)

	c := crc.new_crc32(crc.c_poly_ieee, al)!
	for i in 0..crc.c_crc_table_len {
		e :: c.table_entry(0, i)!
		assert e == t0[i]
	}

	row := t0
	for k in 1..crc.c_crc_slices {
		row = crc.crc32_table_next(t0, row)
		for i in 0..crc.c_crc_table_len {
			e :: c.table_entry(k, i)!
			assert e == row[i]
		}
	}

	oob := false
	c.table_entry(crc.c_crc_slices, 0) or { oob = true }
	assert oob
	oob = false
	c.table_entry(0, -1) or { oob = true }
	assert oob

	c.free()
}

fn custom_polynomials(al mem.Allocator) ! {
	data := []u8{len: 1000, @allocator: al}
	for i in 0..1000 {
		data[i] = u8((i * 7) % 251)
	}

	ieee := crc.new_crc32(crc.c_poly_ieee, al)!
	assert ieee.polynomial() == crc.c_poly_ieee
	assert ieee.checksum_string('123456789') == u32(0xCBF43926)
	assert ieee.checksum(data) == crc.crc32_bytes(data)
	assert ieee.checksum([]u8{}) == u32(0)

	cast := crc.new_crc32(crc.c_poly_castagnoli, al)!
	assert cast.checksum_string('123456789') == u32(0xE3069283)
	assert cast.checksum_string('') == u32(0)
	assert cast.checksum(data) == u32(0xA345377A)

	koop := crc.new_crc32(crc.c_poly_koopman, al)!
	assert koop.checksum_string('123456789') == u32(0x2D3DD0AE)

	assert cast.checksum(data) != ieee.checksum(data)

	p :: &u8(data.data)
	acc := cast.begin()
	acc = cast.update(acc, p, 7)
	acc = cast.update(acc, p + 7, 993)
	assert cast.end(acc) == cast.checksum(data)

	koop.generate_table(crc.c_poly_castagnoli)
	assert koop.polynomial() == crc.c_poly_castagnoli
	assert koop.checksum_string('123456789') == u32(0xE3069283)

	ieee.free()
	cast.free()
	koop.free()
	data.free()
}

fn main() {
	al := mem.default_allocator()
	baked(al) or { panic(err.msg()) }
	generated_matches_baked(al) or { panic(err.msg()) }
	custom_polynomials(al) or { panic(err.msg()) }
}
