// NOTE: lexer_test_helpers.w is meant to help test the tokens produced by the W lexer
$import mem
$import w.lexer
$import w.token

// lex returns the tokens of `source`, whitespace and newlines included.
fn lex(source string, a mem.Allocator) []token.Token {
	l := lexer.make(buffer: source.bytes(a), input_id: 0, allocator: a, keep_ignored: true)
	toks := l.lex_all()
	if l.errors.len > 0 {
		panic('lexing `${source}` failed: ${l.errors[0].text}')
	}
	return toks
}

// token_kinds returns the kinds of the tokens of `source` that are not in `ignore`.
fn token_kinds(source string, ignore []token.Kind, a mem.Allocator) []token.Kind {
	res := []token.Kind{@allocator: a}
	for _, tok in lex(source, a) {
		if tok.kind !in ignore {
			res << tok.kind
		}
	}
	return res
}

// first_lexeme returns the lexeme of the first token of `source` that is not in `ignore`.
fn first_lexeme(source string, ignore []token.Kind, a mem.Allocator) string {
	for _, tok in lex(source, a) {
		if tok.kind !in ignore {
			return tok.lexeme
		}
	}
	panic('no token outside of `ignore` in `${source}`')
}
