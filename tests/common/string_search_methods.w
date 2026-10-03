fn test_index() {
	s :: 'abcabca'
	assert (s.index('ca') or { -1 }) == 2
	assert (s.index('bca') or { -1 }) == 1
	assert (s.index('abc') or { -1 }) == 0
	assert (s.index('z') or { -1 }) == -1
	assert (s.index('') or { -1 }) == -1
}

fn test_last_index() {
	assert ('abcabca'.last_index('ca') or { -1 }) == 5
	assert ('abcabca'.last_index('ab') or { -1 }) == 3
	assert ('abcabca'.last_index('b') or { -1 }) == 4
	assert ('Zabcabca'.last_index('Z') or { -1 }) == 0
	assert ('Zabcabca'.last_index('Y') or { -1 }) == -1
}

fn test_contains() {
	s :: 'view.v'
	assert s.contains('vi')
	assert !s.contains('random')
	assert ''.contains('')
	assert 'abc'.contains('')
}

fn test_all_before() {
	s :: 'fn hello fn'
	assert s.all_before(' ') == 'fn'
	assert s.all_before('2') == s
	assert s.all_before('') == s
}

fn test_all_before_last() {
	s :: 'fn hello fn'
	assert s.all_before_last(' ') == 'fn hello'
	assert s.all_before_last('2') == s
	assert s.all_before_last('') == s
}

fn test_all_after() {
	s :: 'fn hello'
	assert s.all_after('fn ') == 'hello'
	assert s.all_after('test') == s
	assert s.all_after('') == s
	assert s.all_after('e') == 'llo'
}

fn test_all_after_last() {
	s :: '23:34:45.234'
	assert s.all_after_last(':') == '45.234'
	assert s.all_after_last('z') == s
	assert s.all_after_last('') == s
}

// TODO: turn into a W _test.w
fn main() {
	test_index()
	test_last_index()
	test_contains()
	test_all_before()
	test_all_before_last()
	test_all_after()
	test_all_after_last()
}
