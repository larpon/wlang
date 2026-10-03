@[params]
struct Conf {
	inc int = 1
}

struct Box {
	base int
}

fn (b Box) bump(c Conf) int {
	return b.base + c.inc
}

fn test_trailing_struct_syntax_method() {
	bx := Box{base: 10}
	assert bx.bump() == 11
	assert bx.bump(inc: 5) == 15
	assert bx.bump(Conf{inc: 9}) == 19
}
