$import mem

fn test_trim() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	assert 'banana'.trim('bna', a) == ''
	assert 'abc'.trim('ac', a) == 'b'
	assert 'aaabccc'.trim('ac', a) == 'b'
	assert 'あいうえお'.trim('あい', a) == 'うえお'
	arena.free()
}

fn test_trim_left() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	s := 'module main'
	assert s.trim_left(' ', a) == 'module main'
	s = ' module main'
	assert s.trim_left(' ', a) == 'module main'

	s = 'banana'
	assert s.trim_left('ba', a) == 'nana'
	assert s.trim_left('ban', a) == ''
	assert 'あいうえお'.trim_left('あい', a) == 'うえお'
	arena.free()
}

fn test_trim_right() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	s := 'module main'
	assert s.trim_right(' ', a) == 'module main'
	s = 'module main '
	assert s.trim_right(' ', a) == 'module main'

	s = 'banana'
	assert s.trim_right('na', a) == 'b'
	assert s.trim_right('ban', a) == ''
	assert 'あいうえお'.trim_right('うえお', a) == 'あい'
	arena.free()
}

fn test_trim_edges() {
	arena := mem.make_arena(cap: 64 * 1024)
	a :: arena.allocator()
	assert ''.trim_left(' ', a) == ''
	assert ''.trim_right(' ', a) == ''
	assert ''.trim(' ', a) == ''
	assert 'abc'.trim('', a) == 'abc'
	assert 'abc'.trim('xyz', a) == 'abc'
	assert 'あいう'.trim('a', a) == 'あいう'
	assert 'abc'.trim_left('', a) == 'abc'
	assert 'abc'.trim_right('', a) == 'abc'
	assert 'abc'.trim_left('xyz', a) == 'abc'
	assert 'abc'.trim_right('xyz', a) == 'abc'

	assert 'あいう'.trim_left('a', a) == 'あいう'
	assert 'あいう'.trim_right('a', a) == 'あいう'
	arena.free()
}
