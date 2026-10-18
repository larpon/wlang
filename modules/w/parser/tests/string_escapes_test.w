$import mem

$load './parser_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_escape_sequences_are_processed_in_parsed_string_values() {
	// scope_string for StringExpr returns: original_delimiter + processed_value + original_delimiter.
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string(r'"hello\nworld"', a) == '"hello\nworld"' // double-quoted: \n -> actual newline
	assert scope_string(r'"tab\there"', a) == '"tab\there"' // \t -> actual tab
	assert scope_string(r'"back\\slash"', a) == '"back\\slash"' // \\ -> actual backslash
	assert scope_string(r'"double\"quote"', a) == '"double"quote"' // \" -> actual double quote, delim preserved
	assert scope_string('"single\\\'quote"', a) == '"single\'quote"' // \' -> actual single quote
	assert scope_string('"null\\0char"', a) == '"null\0char"' // \0 -> actual null byte
	assert scope_string(r"'hello\nworld'", a) == "'hello\nworld'" // single-quoted: \n -> actual newline
	assert scope_string(r"'tab\there'", a) == "'tab\there'" // \t -> actual tab
	assert scope_string(r"'back\\slash'", a) == "'back\\slash'" // \\ -> actual backslash
	assert scope_string('\'double\\"quote\'', a) == '\'double"quote\'' // \" -> actual double quote inside single-quoted
	assert scope_string("'single\\'quote'", a) == "'single'quote'" // \' -> actual single quote, delim preserved
	assert scope_string("'null\\0char'", a) == "'null\0char'" // \0 -> actual null byte
}

fn test_hex_and_esc_escape_sequences_decode_to_bytes() {
	// `\xHH` decodes 1-2 hex digits to a byte
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert scope_string(r'"\x1b[0m"', a) == '"\x1b[0m"' // \x1b -> ESC byte
	assert scope_string(r'"\e[31m"', a) == '"\x1b[31m"' // \e -> ESC byte
	assert scope_string(r'"\x41BC"', a) == '"ABC"' // \x41 -> 'A' (stops after 2 hex digits, 'B' is literal)
	assert scope_string(r'"\x1"', a) == '"\x01"' // single hex digit is allowed
	assert scope_string(r'"\xg"', a) == '"\\xg"' // no hex digit after \x (backslash should be kept)
	assert scope_string(r"'\x1b\e'", a) == "'\x1b\x1b'" // both forms in one string
}
