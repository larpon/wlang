fn test_hex() {
	assert u8(15).hex() == '0f'
	assert u8(255).hex() == 'ff'
	assert u8(0).hex() == '00'
	assert i8(15).hex() == '0f'
	assert u16(200).hex() == 'c8'
	assert u16(0).hex() == '0'
	assert i16(200).hex() == 'c8'
	assert u32(2).hex() == '2'
	assert int(200).hex() == 'c8'
	assert u64(2000).hex() == '7d0'
	assert i64(2021).hex() == '7e5'
	assert i64(-200).hex() == 'ffffffffffffff38'
	c :char: `A`
	assert c.str() == 'A'
	assert '${c}' == 'A'
	assert c.hex() == '41'
	assert char(`Z`).hex() == '5a'
	assert char(` `).hex() == '20'
}

fn test_rune_length_in_bytes() {
	a :rune: 65 // 'A' - fits in 1 byte
	assert a.length_in_bytes() == 1

	b :rune: 0x80 // first 2-byte code point
	assert b.length_in_bytes() == 2

	c :rune: 0x800 // 'ࠀ' - first 3-byte code point
	assert c.length_in_bytes() == 3

	d :rune: 0x10000 // '𐀀' - first 4-byte code point
	assert d.length_in_bytes() == 4

	e :rune: 0xD800 // (invalid)
	assert e.length_in_bytes() == -1

	f :rune: 0x110000 // beyond 0x10FFFF (invalid)
	assert f.length_in_bytes() == -1

	la :rune: `A` // U+0041 ASCII, 1 byte
	assert la.length_in_bytes() == 1

	lb :rune: `é` // U+00E9 Latin-1 supplement, 2 bytes
	assert lb.length_in_bytes() == 2

	lc :rune: `あ` // U+3042 Hiragana, 3 bytes
	assert lc.length_in_bytes() == 3

	ld :rune: `🎉` // U+1F389 emoji, 4 bytes
	assert ld.length_in_bytes() == 4

	// no `:rune:` hint
	ia :: `A`
	assert ia.length_in_bytes() == 1

	ib :: `é`
	assert ib.length_in_bytes() == 2

	ic :: `あ`
	assert ic.length_in_bytes() == 3

	id :: `🎉`
	assert id.length_in_bytes() == 4

	assert `A`.length_in_bytes() == 1
	assert `é`.length_in_bytes() == 2
	assert `あ`.length_in_bytes() == 3
	assert `🎉`.length_in_bytes() == 4

	ca :: u32(65)
	assert rune(ca).length_in_bytes() == 1
	assert rune(u32(0x800)).length_in_bytes() == 3

	cr := rune(ca)
	assert cr.length_in_bytes() == 1
}

fn test_u8_utf8_char_len() {
	assert u8(0x41).utf8_char_len() == 1
	assert u8(0x7f).utf8_char_len() == 1
	assert u8(0xc3).utf8_char_len() == 2
	assert u8(0xdf).utf8_char_len() == 2
	assert u8(0xe2).utf8_char_len() == 3
	assert u8(0xef).utf8_char_len() == 3
	assert u8(0xf0).utf8_char_len() == 4
	assert u8(0xf7).utf8_char_len() == 4
	// continuation bytes count as one byte, `0xf8`-`0xff` as four
	assert u8(0x80).utf8_char_len() == 1
	assert u8(0xbf).utf8_char_len() == 1
	assert u8(0xf8).utf8_char_len() == 4
	assert u8(0xff).utf8_char_len() == 4
	s := 'aä€😀'
	assert s.str[0].utf8_char_len() == 1
	assert s.str[1].utf8_char_len() == 2
	assert s.str[3].utf8_char_len() == 3
	assert s.str[6].utf8_char_len() == 4
}

fn test_bool_str() {
	b :: true
	assert b.str() == 'true'

	c :: false
	assert c.str() == 'false'

	assert true.str() == 'true'
	assert false.str() == 'false'
}
