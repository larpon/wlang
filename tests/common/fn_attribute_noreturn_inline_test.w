enum Color {
	red
	green
	blue
}

@[noreturn]
fn stop(msg string) {
	panic(msg)
}

@[noreturn]
fn spin() {
	for {}
}

@[inline]
fn add(a int, b int) int {
	return a + b
}

fn code(c Color) int {
	if c == .red {
		return add(1, 0)
	}
	if c == .green {
		return add(1, 1)
	}
	if c == .blue {
		return add(1, 2)
	}
	stop('unknown color')
}

fn code_or_spin(c Color) int {
	if c == .blue {
		return code(c)
	}
	if code(c) == 0 {
		spin()
	}
	return code(c)
}

fn test_inline() {
	assert add(2, 3) == 5
}

fn test_noreturn_call_ends_fn() {
	assert code(.red) == 1
	assert code(.green) == 2
	assert code_or_spin(.blue) == 3
	assert code_or_spin(.green) == 2
}

fn test_noreturn_call_ends_or_block() {
	n := parse('7') or { stop('not a number') }
	assert n == 7
}

fn parse(s string) !int {
	if s == '7' {
		return 7
	}
	return error('not 7')
}
