fn f(b bool) !int {
	if b {
		return 1
	}
	return error('e', code: 2)
}

fn main() {
	x := f(true) or { err.code }
	assert x == 1
}
