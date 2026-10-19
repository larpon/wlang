// NOTE: fmt_test_helpers.w is meant to help test the W formatter
$import mem
$import w.ast
$import w.facts
$import w.lexer
$import w.parser
$import w.types

c_arena_cap :: u64(16 * 1024 * 1024)

c_idempotent_checks :: 3 // number of extra format passes to do - for good measure

fn format(code string, a mem.Allocator) string {
	l := lexer.make(buffer: code.bytes(a), input_id: 0, keep_ignored: true, allocator: a)
	toks := l.lex_all()
	if l.errors.len > 0 {
		panic('lexing `${code}` failed: ${l.errors[0].text}')
	}
	code_ast := ast.new_ast(a)
	ts := types.new_types(a)
	p := parser.make(
		tokens:    toks
		code_ast:  code_ast
		types_reg: ts
		facts:     facts.new_facts(ts, a)
		mode:      .fmt
		allocator: a
	)
	p.parse()
	if p.errors.len > 0 {
		panic('parsing `${code}` failed: ${p.errors[0].text}')
	}
	return ast.format(code_ast, ts, l.buffer, a)
}

fn expect_formatted(tests #[string]string) {
	assert tests.len > 0
	for code, expected in tests {
		arena := mem.make_arena(cap: c_arena_cap)
		a := arena.allocator()
		actual := format(code, a)
		assert actual == expected, 'for `${code}`:\n  expected: `${expected}`\n  actual:   `${actual}`'@(a)
		prev := actual
		for i in 0..c_idempotent_checks {
			reformatted := format(prev, a)
			assert reformatted == prev, 'for `${code}`: not idempotent at pass ${i + 2}:\n  before: `${prev}`\n  after:  `${reformatted}`'@(a)
			prev = reformatted
		}
		arena.free()
	}
}
