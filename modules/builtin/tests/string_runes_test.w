$import mem

fn test_runes_round_trip() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	for s in ['', 'abc', 'æøå', 'ひらがな 🐈'] {
		runes := s.runes(a)
		assert runes.str(a) == s
		assert '${runes}' == s
	}
	arena.free()
}

fn test_runes_counts_code_points() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	assert 'abc'.runes(a).len == 3
	assert 'æøå'.runes(a).len == 3
	runes :: 'a🐈'.runes(a)
	assert runes.len == 2
	assert runes[0] == `a`
	assert u32(runes[1]) == u32(0x1f408)
	arena.free()
}

fn test_runes_truncated_sequence() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	// `€` is `e2 82 ac`, cut after two bytes
	s := string{str: 'a€'.str, len: 3}
	runes :: s.runes(a)
	assert runes.len == 2
	assert u32(runes[1]) == u32(0x82)
	// a stray continuation byte is one rune
	c := string{str: '€'.str + 1, len: 2}
	assert c.runes(a).len == 2
	arena.free()
}

fn test_str_skips_invalid_code_points() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	runes := [`a`, rune(0xd800), `b`, rune(0x110000), `c`]
	assert runes.str(a) == 'abc'
	arena.free()
}

fn test_range() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	runes := 'ひらがな'.runes(a)
	assert runes.range(1, 3, a).str(a) == 'らが'
	assert runes.range(0, 0, a).len == 0
	assert runes.range(2, 1, a).len == 0
	arena.free()
}
