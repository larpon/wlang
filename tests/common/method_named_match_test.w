struct Lexer {
	pos int
}

fn (l &Lexer) match(expected int) bool {
	return l.pos == expected
}

struct Cursor {
	at int
}

fn (c Cursor) match(expected int) bool {
	return c.at == expected
}

fn test_method_named_match() {
	l := &Lexer{pos: 3}
	assert l.match(3)
	assert !l.match(4)

	c := Cursor{at: 7}
	assert c.match(7)
	assert !c.match(8)

	r :: match l.match(3) {
		true { 1 }
		else { 0 }
	}
	assert r == 1
}
