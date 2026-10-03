@[params]
struct Conf {
	a int = 3
	b int = 4
}

fn sum(c Conf) int {
	return c.a + c.b
}

fn test_trailing_struct_syntax_omit_struct() {
	assert sum() == 7
	assert sum(a: 1) == 5
	assert sum(b: 0) == 3
}
