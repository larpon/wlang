$import mem

$load './parser_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_scope_results() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string('[1, 2, 3]', a) == '([1, 2, 3])'
	assert scope_string('[1.0, 2.0, 3.0]', a) == '([1.0, 2.0, 3.0])'
	assert scope_string('[true, false, true, false]', a) == '([true, false, true, false])'
	assert scope_string('[1 + 2, 2 + 3, 3 + 3]', a) == '([(1 + 2), (2 + 3), (3 + 3)])'
}
