$import mem

$load './parser_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_scope_results() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string('1 - 2', a) == '(1 - 2)'
	assert scope_string('1 * 2', a) == '(1 * 2)'
	assert scope_string('4 / 2', a) == '(4 / 2)'
	assert scope_string('50 / 2 * 2 + 10 - 5', a) == '((((50 / 2) * 2) + 10) - 5)'
	assert scope_string('2 + 50 / 2 - 10 - 5', a) == '(((2 + (50 / 2)) - 10) - 5)'
	assert scope_string('-a * b', a) == '((-a) * b)'
	assert scope_string('!-a', a) == '(!(-a))'
	assert scope_string('a + b + c', a) == '((a + b) + c)'
	assert scope_string('a + b - c', a) == '((a + b) - c)'
	assert scope_string('a * b * c', a) == '((a * b) * c)'
	assert scope_string('a * b / c', a) == '((a * b) / c)'
	assert scope_string('a + b / c', a) == '(a + (b / c))'
	assert scope_string('a + b * c + d / e - f', a) == '(((a + (b * c)) + (d / e)) - f)'
	assert scope_string('3 + 4; -5 * 5', a) == '(3 + 4)((-5) * 5)'
	assert scope_string('5 > 4 == 3 < 4', a) == '((5 > 4) == (3 < 4))'
	assert scope_string('5 < 4 != 3 > 4', a) == '((5 < 4) != (3 > 4))'
	assert scope_string('3 + 4 * 5 == 3 * 1 + 4 * 5', a) == '((3 + (4 * 5)) == ((3 * 1) + (4 * 5)))'
	assert scope_string('[1 + 1, 1 + 2, 1 + 3]', a) == '([(1 + 1), (1 + 2), (1 + 3)])'
	assert scope_string('[1 + 1, 1 + 2, 1 + 3][0]', a) == '(([(1 + 1), (1 + 2), (1 + 3)])[0])'
	assert scope_string('#{1 + 1: 2, 1 + 2: 3, 1 + 3: 4}[3]', a) == '((#{(1 + 1): 2, (1 + 2): 3, (1 + 3): 4})[3])'
}
