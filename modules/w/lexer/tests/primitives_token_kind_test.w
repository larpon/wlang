$import mem
$import w.token

$load './lexer_test_helpers.w'

c_arena_cap :: u64(16 * 1024 * 1024)

fn test_primitive_token_kind() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	ignore := [token.Kind.whitespace, .eof]
	assert token_kinds('a :u8: 1', ignore, a) == [token.Kind.ident, .colon, .ident, .colon, .number]
	assert token_kinds('b :u16: 1', ignore, a) == [token.Kind.ident, .colon, .ident, .colon, .number]
	assert token_kinds('c :rune: `a`', ignore, a) == [token.Kind.ident, .colon, .ident, .colon, .rune]
	assert token_kinds('d :rune: `🌎`', ignore, a) == [token.Kind.ident, .colon, .ident, .colon, .rune]
}
