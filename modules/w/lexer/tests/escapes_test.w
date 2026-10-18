$import mem
$import w.token

$load './lexer_test_helpers.w'

c_arena_cap :: u64(16 * 1024 * 1024)

fn test_token_kind_without_whitespace() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	ignore := [token.Kind.whitespace, .eof]
	assert token_kinds('"\'"', ignore, a) == [token.Kind.string]
	assert token_kinds('\'"\'', ignore, a) == [token.Kind.string]
	assert token_kinds('\'"\'\'"\'', ignore, a) == [token.Kind.string, .string]
	assert token_kinds('"\'""\'"', ignore, a) == [token.Kind.string, .string]
	assert token_kinds(r'`\``', ignore, a) == [token.Kind.rune]
}

fn test_escape_sequence_string_kinds() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	ignore := [token.Kind.whitespace, .eof]
	assert token_kinds(r'"hello\nworld"', ignore, a) == [token.Kind.string] // double-quoted W string
	assert token_kinds(r'"tab\there"', ignore, a) == [token.Kind.string]
	assert token_kinds(r'"back\\slash"', ignore, a) == [token.Kind.string]
	assert token_kinds(r'"double\"quote"', ignore, a) == [token.Kind.string]
	assert token_kinds('"single\\\'quote"', ignore, a) == [token.Kind.string] // W source: "single\'quote"
	assert token_kinds('"null\\0char"', ignore, a) == [token.Kind.string] // W source: "null\0char"
	assert token_kinds('"carriage\\rreturn"', ignore, a) == [token.Kind.string] // W source: "carriage\rreturn"
	assert token_kinds(r"'hello\nworld'", ignore, a) == [token.Kind.string] // single-quoted W string
	assert token_kinds(r"'tab\there'", ignore, a) == [token.Kind.string]
	assert token_kinds(r"'back\\slash'", ignore, a) == [token.Kind.string]
	assert token_kinds('\'double\\"quote\'', ignore, a) == [token.Kind.string] // W source: 'double\"quote'
	assert token_kinds("'single\\'quote'", ignore, a) == [token.Kind.string] // W source: 'single\'quote'
	assert token_kinds("'null\\0char'", ignore, a) == [token.Kind.string] // W source: 'null\0char'
	assert token_kinds("'carriage\\rreturn'", ignore, a) == [token.Kind.string] // W source: 'carriage\rreturn'
}

fn test_escape_sequence_raw_lexemes() {
	// The lexer must preserve raw escape sequences in the lexeme 1:1 as in the source.
	// Escape processing happens in the parser.
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	ignore := [token.Kind.whitespace, .eof]
	assert first_lexeme(r'"hello\nworld"', ignore, a) == r'"hello\nworld"' // double-quoted W string
	assert first_lexeme(r'"tab\there"', ignore, a) == r'"tab\there"'
	assert first_lexeme(r'"back\\slash"', ignore, a) == r'"back\\slash"'
	assert first_lexeme(r'"double\"quote"', ignore, a) == r'"double\"quote"'
	assert first_lexeme('"single\\\'quote"', ignore, a) == '"single\\\'quote"' // W source and lexeme: "single\'quote"
	assert first_lexeme('"null\\0char"', ignore, a) == '"null\\0char"' // W source and lexeme: "null\0char"
	assert first_lexeme(r"'hello\nworld'", ignore, a) == r"'hello\nworld'" // single-quoted W string
	assert first_lexeme(r"'tab\there'", ignore, a) == r"'tab\there'"
	assert first_lexeme(r"'back\\slash'", ignore, a) == r"'back\\slash'"
	assert first_lexeme('\'double\\"quote\'', ignore, a) == '\'double\\"quote\'' // W source and lexeme: 'double\"quote'
	assert first_lexeme("'single\\'quote'", ignore, a) == "'single\\'quote'" // W source and lexeme: 'single\'quote'
	assert first_lexeme("'null\\0char'", ignore, a) == "'null\\0char'" // W source and lexeme: 'null\0char'
}

fn test_hex_and_esc_escape_sequence_string_kinds() {
	// `\xHH` (hex) and `\e` (ESC) escapes
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	ignore := [token.Kind.whitespace, .eof]
	assert token_kinds(r'"\x1b[0m"', ignore, a) == [token.Kind.string]
	assert token_kinds(r'"\e[31m"', ignore, a) == [token.Kind.string]
	assert token_kinds(r'"\x41BC"', ignore, a) == [token.Kind.string]
	assert token_kinds(r"'\x1b[2J'", ignore, a) == [token.Kind.string]
	assert token_kinds(r"'esc\eterm'", ignore, a) == [token.Kind.string]
}
