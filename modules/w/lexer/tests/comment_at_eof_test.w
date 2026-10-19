$import mem
$import w.token

$load './lexer_test_helpers.w'

c_arena_cap :: u64(16 * 1024 * 1024)

// comments returns the comment tokens of `source`.
fn comments(source string, a mem.Allocator) []token.Token {
	res := []token.Token{@allocator: a}
	for _, tok in lex(source, a) {
		if tok.kind == .comment {
			res << tok
		}
	}
	return res
}

fn test_inline_comment_at_eof() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	toks := comments('x := 1 // tail comment', a)
	assert toks.len == 1
	assert toks[0].lexeme == '// tail comment'
}

fn test_block_comment_at_eof() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	toks := comments('x := 1 /* tail block comment */', a)
	assert toks.len == 1
	assert toks[0].lexeme == '/* tail block comment */'
}
