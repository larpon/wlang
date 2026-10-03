struct Conf {
	a int
	b int = 7
}

fn add(base int, c Conf) int {
	return base + c.a + c.b
}

fn test_trailing_struct_syntax_short() {
	assert add(1, a: 2, b: 3) == 6
	assert add(10, b: 5) == 15
	assert add(100, a: 1) == 108
}
