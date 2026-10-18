$import mem
$import w.token

$load './lexer_test_helpers.w'

c_arena_cap :: u64(16 * 1024 * 1024)

fn test_alias_keyword_token_kind() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	ignore := [token.Kind.whitespace, .nl, .eof]
	assert token_kinds('alias', ignore, a) == [token.Kind.key_alias]
	assert token_kinds('alias UInt32 = u32', ignore, a) == [token.Kind.key_alias, .ident, .assign, .ident]
	assert token_kinds('alias rune = u32', ignore, a) == [token.Kind.key_alias, .ident, .assign, .ident]
	assert token_kinds('aliased', ignore, a) == [token.Kind.ident] // identifier prefix must not be tokenized as keyword
}
