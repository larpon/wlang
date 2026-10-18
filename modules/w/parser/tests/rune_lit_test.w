$import mem

$load './parser_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_rune_literal_scope_string_in_out() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string('`a`', a) == '`a`'
	assert scope_string('`🌍`', a) == '`🌍`'
	assert scope_string('`\\n`', a) == '`\\n`'
}
