$import mem

$load './parser_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_scope_results() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string('5 + 5', a) == '(5 + 5)'
	assert scope_string('5 - 5', a) == '(5 - 5)'
	assert scope_string('5 * 5', a) == '(5 * 5)'
	assert scope_string('5 / 5', a) == '(5 / 5)'
	assert scope_string('5 > 5', a) == '(5 > 5)'
	assert scope_string('5 < 5', a) == '(5 < 5)'
	assert scope_string('5 == 5', a) == '(5 == 5)'
	assert scope_string('5 != 5', a) == '(5 != 5)'
}
