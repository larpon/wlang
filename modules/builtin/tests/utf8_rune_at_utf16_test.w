$import mem

fn test_utf8_rune_at_decodes_all_lengths() {
	s :: 'aæ€🐈'
	r1 :: s.utf8_rune_at(0)
	assert r1.code == `a` && r1.len == 1
	r2 :: s.utf8_rune_at(1)
	assert r2.code == `æ` && r2.len == 2
	r3 :: s.utf8_rune_at(3)
	assert r3.code == `€` && r3.len == 3
	r4 :: s.utf8_rune_at(6)
	assert u32(r4.code) == u32(0x1f408) && r4.len == 4
	end :: s.utf8_rune_at(s.len)
	assert u32(end.code) == u32(0xfffd) && end.len == 0
}

fn test_utf8_rune_at_walks_a_string() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	s :: 'ひらがな 🐈 abc'
	runes := []rune{@allocator: a}
	i := u32(0)
	for i < s.len {
		r :: s.utf8_rune_at(i)
		runes << r.code
		i += r.len
	}
	assert runes.str(a) == s
	assert runes.len == s.runes(a).len
	arena.free()
}

fn is_invalid_at(s string, i u32) bool {
	r :: s.utf8_rune_at(i)
	return u32(r.code) == u32(0xfffd) && r.len == 1
}

fn test_utf8_rune_at_rejects_invalid_sequences() {
	// stray continuation byte, cut off `€` (`e2 82 ac`)
	assert is_invalid_at(string{str: '€'.str + 1, len: 2}, 0)
	assert is_invalid_at(string{str: '€'.str, len: 2}, 0)
	// bad continuation byte
	assert is_invalid_at('\xe2\x41\xac', 0)
	// overlong `/` and overlong 3 and 4 byte forms
	assert is_invalid_at('\xc0\xaf', 0)
	assert is_invalid_at('\xe0\x80\xaf', 0)
	assert is_invalid_at('\xf0\x80\x80\xaf', 0)
	// surrogate U+D800 and U+110000
	assert is_invalid_at('\xed\xa0\x80', 0)
	assert is_invalid_at('\xf4\x90\x80\x80', 0)
	// 0xff should never start sequence
	assert is_invalid_at('\xff', 0)
	// largest code point and last before surrogates should be valid
	r :: '\xf4\x8f\xbf\xbf'.utf8_rune_at(0)
	assert u32(r.code) == u32(0x10ffff) && r.len == 4
	r2 :: '\xed\x9f\xbf'.utf8_rune_at(0)
	assert u32(r2.code) == u32(0xd7ff) && r2.len == 3
}

fn test_rune_utf16() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	buf := []u16{len: 2, @allocator: a}
	assert `a`.utf16_len() == 1
	assert `a`.utf16(buf.data) == 1 && buf[0] == u16(0x61)
	assert rune(0x1f408).utf16_len() == 2
	assert rune(0x1f408).utf16(buf.data) == 2
	assert buf[0] == u16(0xd83d) && buf[1] == u16(0xdc08)
	assert rune(0xd800).utf16(buf.data) == 1 && buf[0] == u16(0xfffd)
	assert rune(0x110000).utf16_len() == 1
	arena.free()
}

fn test_to_wide_and_back_with_surrogate_pairs() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	s :: 'a🐈€'
	w :: s.to_wide(allocator: a)
	assert w[0] == u16(0x61)
	assert w[1] == u16(0xd83d) && w[2] == u16(0xdc08)
	assert w[3] == u16(0x20ac)
	assert w[4] == u16(0)
	assert string_from_wide(w, a) == s
	arena.free()
}

fn test_from_wide_lone_surrogate() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	w := []u16{len: 3, @allocator: a}
	w[0] = u16(0x61)
	w[1] = u16(0xd83d)
	w[2] = u16(0x62)
	assert string_from_wide2(w.data, 3, a) == 'a\xef\xbf\xbdb'
	arena.free()
}

fn test_hex_padded() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	assert u64(0x2f).hex_padded(4, a) == '002f'
	assert u64(0).hex_padded(4, a) == '0000'
	assert u64(0xabcdef).hex_padded(4, a) == 'abcdef'
	assert u64(0).hex_padded(0, a) == '0'
	arena.free()
}
