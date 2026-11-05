$import mem
$import w.lexer
$import w.token

fn count_kind(toks []token.Token, k token.Kind) int {
	n := 0
	for _, t in toks {
		if t.kind == k {
			n = n + 1
		}
	}
	return n
}

fn main() {
	arena := mem.make_arena(cap: 262144)
	al := arena.allocator()

	l := lexer.make(buffer: 'x := 10 + 2'.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	toks :: l.lex_all()
	assert toks.len == 10
	assert toks[0].kind == .ident
	assert toks[0].lexeme == 'x'
	assert toks[2].kind == .decl_assign
	assert toks[4].kind == .number
	assert toks[4].lexeme == '10'
	assert toks[6].kind == .plus
	assert toks[8].kind == .number
	assert toks[8].lexeme == '2'
	assert toks[9].kind == .eof
	assert l.errors.len == 0

	l2 := lexer.make(buffer: "fn main() {\n\tprintln('hi')\n}".bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	t2 :: l2.lex_all()
	assert t2[0].kind == .key_fn
	assert t2[2].kind == .ident
	assert t2[2].lexeme == 'main'
	assert t2[3].kind == .lpar
	assert t2[4].kind == .rpar
	assert t2[6].kind == .lcbr
	assert t2[7].kind == .nl
	str_i := 0
	for i, t in t2 {
		if t.kind == .string {
			str_i = i
		}
	}
	assert t2[str_i].lexeme == "'hi'"
	assert t2[str_i].pos.line == 2

	l3 := lexer.make(buffer: 'a >>>= b << c && d !in e'.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	t3 := l3.lex_all()
	assert count_kind(t3, .unsigned_right_shift_assign) == 1
	assert count_kind(t3, .left_shift) == 1
	assert count_kind(t3, .and) == 1
	assert count_kind(t3, .not_in) == 1
	assert l3.errors.len == 0

	l4 := lexer.make(buffer: 'p := &&x'.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	t4 := l4.lex_all()
	assert count_kind(t4, .amp) == 2
	assert count_kind(t4, .and) == 0

	l5 := lexer.make(buffer: '// line\n/* a /* b */ c */ x'.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	t5 := l5.lex_all()
	assert t5[0].kind == .comment
	assert t5[0].lexeme == '// line'
	assert count_kind(t5, .comment) == 2
	assert l5.errors.len == 0

	dl :: '$'
	l6 := lexer.make(buffer: 'r := `A`\ns := \'v=${dl}{a.b(1)} w\''.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	t6 := l6.lex_all()
	assert count_kind(t6, .rune) == 1
	interp := 0
	for i, t in t6 {
		if t.kind == .string {
			interp = i
		}
	}
	assert t6[interp].lexeme == "'v=${dl}{a.b(1)} w'"

	l7 := lexer.make(buffer: 'a := 0xff_00 + 0b1010 + 1e-3 + 1..2'.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	t7 := l7.lex_all()
	assert count_kind(t7, .number) == 5
	assert count_kind(t7, .dot_dot) == 1
	assert l7.errors.len == 0

	l8 := lexer.make(buffer: 'bad := 1_'.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	t8 := l8.lex_all()
	assert count_kind(t8, .error) == 1
	assert l8.errors.len == 1

	l9 := lexer.make(buffer: 'c := a ** b'.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	l9.lex_all()
	assert l9.errors.len == 1

	l10 := lexer.make(buffer: '$if @os.linux {'.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	t10 := l10.lex_all()
	assert t10[0].kind == .dollar
	assert t10[1].kind == .ident
	assert t10[1].lexeme == 'if'
	assert count_kind(t10, .at) == 1

	src := '// c\nx := 10 + 2\n'
	l11 := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	t11 := l11.lex_all()
	assert count_kind(t11, .whitespace) == 0
	assert count_kind(t11, .nl) == 0
	assert count_kind(t11, .comment) == 0
	assert t11.len == 6
	assert t11[0].lexeme == 'x'
	assert t11[2].lexeme == '10'
	assert t11[4].lexeme == '2'
	assert t11[5].kind == .eof
	l12 := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al, keep_ignored: true)
	t12 :: l12.lex_all()
	assert t12.len == 13

	arena.free()
}
