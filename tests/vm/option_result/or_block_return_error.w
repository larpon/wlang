fn f() !int {
	return 1
}

fn wrap() !int {
	return f() or {
		return error('e', code: 2)
	}
}

fn main() {
	n := wrap() or { 0 }
	assert n == 1
}
