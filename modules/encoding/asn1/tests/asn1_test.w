$import encoding.asn1
$import encoding.hex
$import math.big
$import time

fn der_hex(w &asn1.Writer) string {
	return hex.encode(w.bytes() or { panic(err.msg()) })
}

fn bytes_of(s string) []u8 {
	return hex.decode(s) or { panic(err.msg()) }
}

fn test_write_integers() {
	cases := #{
		'0': '020100'
		'127': '02017f'
		'128': '02020080'
		'256': '02020100'
		'-1': '0201ff'
		'-128': '020180'
		'-129': '0202ff7f'
		'9223372036854775807': '02087fffffffffffffff'
		'-9223372036854775808': '02088000000000000000'
	}
	for text, want in cases {
		w := asn1.make_writer()
		w.write_integer_i64(text.i64())
		assert der_hex(&w) == want, text
		r := asn1.make_reader(w.bytes()!)
		assert r.read_integer_i64()! == text.i64()
		assert r.is_empty()
		w.free()
	}
}

fn test_integer_bytes() {
	w := asn1.make_writer()
	w.write_integer_bytes([u8(0x00), 0x00, 0x80, 0x01])
	w.write_integer_bytes([u8(0x7f)])
	w.write_integer_bytes([]u8{})
	assert der_hex(&w) == '020300800102017f020100'
	r := asn1.make_reader(w.bytes()!)
	assert hex.encode(r.read_integer_bytes()!) == '8001'
	assert hex.encode(r.read_integer_bytes()!) == '7f'
	assert r.read_integer_bytes()!.len == 0
	w.free()
}

fn test_big_integer() {
	value := big.integer_from_string('-123456789012345678901234567890')!
	w := asn1.make_writer()
	w.write_big_integer(&value)
	positive := big.integer_from_string('340282366920938463463374607431768211456')!
	w.write_big_integer(&positive)
	r := asn1.make_reader(w.bytes()!)
	assert r.read_big_integer()! == value
	assert r.read_big_integer()! == positive
	r2 := asn1.make_reader(w.bytes()!)
	r2.read_element()!
	assert hex.encode(r2.read_element()!.raw) == '02110100000000000000000000000000000000'
	w.free()
}

fn test_oids() {
	w := asn1.make_writer()
	w.write_oid('1.2.840.113549.1.1.11')!
	w.write_oid('2.5.4.3')!
	w.write_oid('2.999.3')!
	assert der_hex(&w) == '06092a864886f70d01010b06035504030603883703'
	r := asn1.make_reader(w.bytes()!)
	element := r.read_element()!
	assert element.is_oid('1.2.840.113549.1.1.11')
	assert !element.is_oid('1.2.840.113549.1.1.1')
	assert !element.is_oid('1.2.840.113549.1.1.11.1')
	assert element.oid_value()! == '1.2.840.113549.1.1.11'
	assert r.read_oid()! == '2.5.4.3'
	assert r.read_oid()! == '2.999.3'
	failed := 0
	w.write_oid('3.1') or { failed++ }
	w.write_oid('1.40') or { failed++ }
	w.write_oid('1..2') or { failed++ }
	w.write_oid('1') or { failed++ }
	assert failed == 4
	w.free()
}

fn test_lengths() {
	for length in [0, 1, 127, 128, 255, 256, 65535, 65536] {
		data := []u8{len: length, init: 0x5a}
		w := asn1.make_writer()
		w.write_octet_string(data)
		out := w.bytes()!
		header := hex.encode(out.slice_view(0, out.len - length))
		want := match length {
			0 { '0400' }
			1 { '0401' }
			127 { '047f' }
			128 { '048180' }
			255 { '0481ff' }
			256 { '04820100' }
			65535 { '0482ffff' }
			else { '0483010000' }
		}
		assert header == want, length.str()
		r := asn1.make_reader(out)
		assert r.read_octet_string()! == data
		w.free()
		data.free()
	}
}

fn test_nested_long_lengths() {
	w := asn1.make_writer()
	w.begin_sequence()
	w.begin_explicit(0)!
	w.write_octet_string([]u8{len: 200})
	w.end()!
	w.write_boolean(true)
	w.end()!
	out := w.bytes()!
	assert hex.encode(out.slice_view(0, 9)) == '3081d1a081cb0481c8'
	r := asn1.make_reader(out)
	seq := r.read_sequence()!
	inner := seq.read_explicit(0)!
	assert inner.read_octet_string()!.len == 200
	assert inner.is_empty()
	assert seq.read_boolean()!
	assert seq.is_empty()
	assert r.is_empty()
	w.free()
}

fn test_misc_types() {
	w := asn1.make_writer()
	w.begin_sequence()
	w.write_boolean(false)
	w.write_null()
	w.write_bit_string([u8(0x6e), 0x5d, 0xc0], 6)!
	w.write_string(asn1.c_tag_printable_string, 'US')!
	w.write_string(asn1.c_tag_utf8_string, 'København')!
	w.write_string(asn1.c_tag_bmp_string, 'Ab€')!
	w.write_element(asn1.context_tag(2, false)!, [u8(1), 2])!
	w.end()!
	r := asn1.make_reader(w.bytes()!)
	seq := r.read_sequence()!
	assert !seq.read_boolean()!
	seq.read_null()!
	bits := seq.read_bit_string()!
	assert bits.unused_bits == 6
	assert hex.encode(bits.bytes) == '6e5dc0'
	assert seq.read_string()! == 'US'
	assert seq.read_string()! == 'København'
	bmp := seq.read_element()!
	assert hex.encode(bmp.content) == '0041006220ac'
	assert bmp.string_value()! == 'Ab€'
	assert seq.has_tag(0x82)
	implicit := seq.read_expect(asn1.context_tag(2, false)!)!
	assert implicit.class == asn1.c_class_context
	assert !implicit.constructed
	assert implicit.number == 2
	assert implicit.content == [u8(1), 2]
	assert seq.is_empty()
	if _ := seq.peek_tag() {
		assert false
	}
	w.free()
}

fn string_hex(tag u8, text string) string {
	w := asn1.make_writer()
	defer {
		w.free()
	}
	w.write_string(tag, text) or { panic(err.msg()) }
	r := asn1.make_reader(w.bytes() or { panic(err.msg()) })
	decoded := r.read_string() or { panic(err.msg()) }
	assert decoded == text, text
	return der_hex(&w)
}

fn test_strings() {
	assert string_hex(asn1.c_tag_t61_string, 'Aæ') == '140241e6'
	assert string_hex(asn1.c_tag_bmp_string, 'A😀') == '1e060041d83dde00'
	assert string_hex(asn1.c_tag_universal_string, 'A😀') == '1c08000000410001f600'
	assert string_hex(asn1.c_tag_numeric_string, '12 3') == '120431322033'
	assert string_hex(asn1.c_tag_visible_string, 'a~') == '1a02617e'
	assert string_hex(asn1.c_tag_ia5_string, 'a@b') == '1603614062'
	assert string_hex(asn1.c_tag_printable_string, '*.example.com') == '130d2a2e6578616d706c652e636f6d'
	w := asn1.make_writer()
	failed := 0
	w.write_string(asn1.c_tag_t61_string, 'A€') or { failed++ }
	w.write_string(asn1.c_tag_printable_string, 'a@b') or { failed++ }
	w.write_string(asn1.c_tag_numeric_string, '1a') or { failed++ }
	w.write_string(asn1.c_tag_ia5_string, 'æ') or { failed++ }
	w.write_string(asn1.c_tag_integer, 'x') or { failed++ }
	assert failed == 5
	assert w.bytes()!.len == 0
	w.free()
}

fn test_times() {
	w := asn1.make_writer()
	t1 := time.unix_nanosecond(1794851959, 0) // 2026-11-16 17:59:19
	t2 := time.unix_nanosecond(2658333559, 0) // 2054-03-28 17:59:19
	t3 := time.unix_nanosecond(-631152000, 0) // 1950-01-01
	t4 := time.unix_nanosecond(-631152001, 0) // 1949-12-31 23:59:59
	w.write_time(t1)!
	w.write_time(t2)!
	w.write_time(t3)!
	w.write_time(t4)!
	r := asn1.make_reader(w.bytes()!)
	e1 := r.read_element()!
	assert e1.tag == asn1.c_tag_utc_time
	assert e1.content.bytestr() == '261116175919Z'
	assert e1.time_value()!.unix() == t1.unix()
	e2 := r.read_element()!
	assert e2.tag == asn1.c_tag_generalized_time
	assert e2.time_value()!.unix() == t2.unix()
	e3 := r.read_element()!
	assert e3.content.bytestr() == '500101000000Z'
	assert e3.time_value()!.unix() == t3.unix()
	e4 := r.read_element()!
	assert e4.content.bytestr() == '19491231235959Z'
	assert e4.time_value()!.unix() == t4.unix()
	w.free()
	month13 := asn1.make_reader(bytes_of('170d3236313331363137353931395a'))
	failed := false
	month13.read_time() or {
		failed = true
		time.Time{}
	}
	assert failed
}

fn test_set_of_sorting() {
	w := asn1.make_writer()
	w.begin_set()
	w.write_integer_i64(300)
	w.write_octet_string([u8(1)])
	w.write_integer_i64(5)
	w.write_boolean(true)
	w.end_set_of()!
	assert der_hex(&w) == '310d0101ff0201050202012c040101'
	w.free()
}

fn decode_by_tag(e &asn1.Element) ! {
	match e.tag {
		asn1.c_tag_integer { e.integer_i64()! }
		asn1.c_tag_boolean { e.boolean()! }
		asn1.c_tag_oid { e.oid_value()! }
		asn1.c_tag_bit_string { e.bit_string()! }
		asn1.c_tag_utc_time, asn1.c_tag_generalized_time { e.time_value()! }
		else { e.string_value()! }
	}
}

fn expect_read_error(der_hex_text string) {
	r := asn1.make_reader(bytes_of(der_hex_text))
	element := r.read_element() or { return }
	decode_by_tag(&element) or { return }
	panic('expected an error for ${der_hex_text}')
}

fn test_errors() {
	expect_read_error('') // empty
	expect_read_error('04') // no length
	expect_read_error('0403aabb') // short value
	expect_read_error('30800201000000') // indefinite length
	expect_read_error('04817f${'aa'.repeat(127)}') // non minimal long length
	expect_read_error('0482007f${'aa'.repeat(127)}') // leading zero length byte
	expect_read_error('1f2000') // high tag number
	expect_read_error('0200') // empty INTEGER
	expect_read_error('0202007f') // non minimal INTEGER
	expect_read_error('0202ff80') // non minimal negative INTEGER
	expect_read_error('0209010000000000000000') // INTEGER too large for i64
	expect_read_error('010101') // BOOLEAN not 0x00 or 0xff
	expect_read_error('06028001') // OID arc with leading 0x80
	expect_read_error('060188') // truncated OID
	expect_read_error('03020801') // BIT STRING unused bits > 7
	expect_read_error('030201ff') // BIT STRING with set unused bit
	expect_read_error('0481ff00') // long form length longer than data
	expect_read_error('060b2affffffffffffffffff7f') // OID arc above 64 bits
	expect_read_error('0c01ff') // UTF8String with invalid UTF-8
	expect_read_error('130140') // PrintableString with `@`
	expect_read_error('120141') // NumericString with a letter
	expect_read_error('160180') // IA5String with a byte above 0x7f
	expect_read_error('1a017f') // VisibleString with DEL
	expect_read_error('1e01d8') // BMPString with odd length
	expect_read_error('1e02d800') // BMPString with a lone high surrogate
	expect_read_error('1e04dc000041') // BMPString with a lone low surrogate
	expect_read_error('1c03000041') // UniversalString length not a multiple of 4
	expect_read_error('1c0400110000') // UniversalString above U+10FFFF
	expect_read_error('1c040000d800') // UniversalString surrogate
	expect_read_error('050100') // string_value of NULL
	expect_read_error('170c323631313136313735393139') // UTCTime without `Z`, too short
	expect_read_error('170d3236313131363137353931392b') // UTCTime without `Z`
	expect_read_error('170d32363131313631373539313a5a') // UTCTime with a non digit
	expect_read_error('180e3230353430333238313735393139') // GeneralizedTime too short
	expect_read_error('181332303534303332383137353931392e3132305a') // fraction with trailing zero
	expect_read_error('181032303534303332383137353931392e5a') // fraction without digits
	expect_read_error('181a32303534303332383137353931392e313233343536373839315a') // fraction of 10 digits
	failed := 0
	r := asn1.make_reader(bytes_of('020101'))
	r.read_expect(asn1.c_tag_boolean) or {
		failed++
		asn1.Element{}
	}
	r.read_sequence() or {
		failed++
		asn1.Reader{}
	}
	r2 := asn1.make_reader(bytes_of('0201ff'))
	r2.read_integer_bytes() or {
		failed++
		[]u8{}
	}
	assert r2.read_integer_i64()! == -1 // the failed read did not move past the element
	empty := asn1.make_reader([]u8{})
	empty.read_expect(asn1.c_tag_integer) or {
		failed++
		asn1.Element{}
	}
	trailing := asn1.make_reader(bytes_of('0500'))
	trailing.check_empty() or { failed++ }
	asn1.context_tag(31, false) or {
		failed++
		u8(0)
	}
	assert failed == 6
	assert hex.encode(trailing.rest()) == '0500'
	trailing.read_null()!
	trailing.check_empty()!
	element := asn1.make_reader(bytes_of('0500')).read_element()!
	assert !element.is_oid('0.0')
	element.time_value() or {
		failed++
		time.Time{}
	}
	assert failed == 7
}

fn test_writer_errors() {
	w := asn1.make_writer()
	failed := 0
	w.end() or { failed++ }
	w.end_set_of() or { failed++ }
	w.begin(0x1f) or { failed++ }
	w.begin_explicit(31) or { failed++ }
	w.write_element(0x3f, []u8{}) or { failed++ }
	w.write_bit_string([u8(0x01)], 8) or { failed++ }
	w.write_bit_string([]u8{}, 3) or { failed++ }
	w.write_bit_string([u8(0x01)], 1) or { failed++ }
	w.write_utc_time(time.unix_nanosecond(2840140800, 0)) or { failed++ } // 2060-01-01
	w.write_generalized_time(time.unix_nanosecond(253402300800, 0)) or { failed++ } // 10000-01-01
	w.write_oid('1.2.18446744073709551616') or { failed++ }
	w.write_oid('2.18446744073709551536') or { failed++ }
	assert failed == 12
	assert w.bytes()!.len == 0
	w.begin_sequence()
	w.bytes() or { failed++ }
	w.clone_bytes() or { failed++ }
	assert failed == 14
	w.end()!
	copy := w.clone_bytes()!
	assert hex.encode(copy) == '3000'
	copy.free()
	w.begin_set()
	w.write_raw([u8(0x04), 0x05])
	w.end_set_of() or { failed++ }
	assert failed == 15
	w.free()
}

fn test_set_and_enumerated() {
	w := asn1.make_writer()
	w.begin_set()
	w.write_enumerated(3)
	w.write_enumerated(-2)
	w.end()!
	assert der_hex(&w) == '31060a01030a01fe'
	r := asn1.make_reader(w.bytes()!)
	set := r.read_set()!
	assert set.read_enumerated()! == 3
	assert set.read_enumerated()! == -2
	set.check_empty()!
	w.free()
}

fn test_negative_big_integers() {
	cases := #{
		'-1': '0201ff'
		'-128': '020180'
		'-129': '0202ff7f'
		'-256': '0202ff00'
		'-32768': '02028000'
		'-32769': '0203ff7fff'
	}
	for text, want in cases {
		value := big.integer_from_string(text)!
		w := asn1.make_writer()
		w.write_big_integer(&value)
		assert der_hex(&w) == want, text
		r := asn1.make_reader(w.bytes()!)
		assert r.read_big_integer()! == value, text
		w.free()
	}
}

fn test_large_oid_arcs() {
	w := asn1.make_writer()
	w.write_oid('1.2.4294967296.18446744073709551615')!
	w.write_oid('2.18446744073709551535')!
	r := asn1.make_reader(w.bytes()!)
	element := r.read_element()!
	assert element.oid_value()! == '1.2.4294967296.18446744073709551615'
	assert element.is_oid('1.2.4294967296.18446744073709551615')
	assert !element.is_oid('1.2.4294967296.18446744073709551616')
	assert !element.is_oid('1.2.4294967296.36893488147419103231')
	assert r.read_oid()! == '2.18446744073709551535'
	w.free()
}

fn test_generalized_time_fraction() {
	r := asn1.make_reader(bytes_of('181332303534303332383137353931392e3132355a'))
	t := r.read_time()!
	assert t.unix() == 2658333559
	assert t.nanosecond == 125000000
}
