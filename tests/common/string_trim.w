$import mem

fn test_trim(a mem.Allocator) {
	assert 'banana'.trim('bna', a) == ''
	assert 'abc'.trim('ac', a) == 'b'
	assert 'aaabccc'.trim('ac', a) == 'b'
	assert 'あいうえお'.trim('あい', a) == 'うえお'
}

fn test_trim_left(a mem.Allocator) {
	s := 'module main'
	assert s.trim_left(' ', a) == 'module main'
	s = ' module main'
	assert s.trim_left(' ', a) == 'module main'

	s = 'banana'
	assert s.trim_left('ba', a) == 'nana'
	assert s.trim_left('ban', a) == ''
	assert 'あいうえお'.trim_left('あい', a) == 'うえお'
}

fn test_trim_right(a mem.Allocator) {
	s := 'module main'
	assert s.trim_right(' ', a) == 'module main'
	s = 'module main '
	assert s.trim_right(' ', a) == 'module main'

	s = 'banana'
	assert s.trim_right('na', a) == 'b'
	assert s.trim_right('ban', a) == ''
	assert 'あいうえお'.trim_right('うえお', a) == 'あい'
}

fn test_trim_edges(a mem.Allocator) {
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
}

fn main() {
	arena := mem.make_arena(64 * 1024)
	a :: arena.allocator()
	test_trim(a)
	test_trim_left(a)
	test_trim_right(a)
	test_trim_edges(a)
	arena.free()
	println('ok')
}
