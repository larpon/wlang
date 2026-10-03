fn f(bad bool) !int {
	if bad {
		return error('boom')
	}
	return 5
}

fn g() !int {
	return error('with code', code: 7)
}

fn main() {
	ok := f(false) or {
		assert false
		0
	}
	assert ok == 5

	bad := f(true) or {
		assert err.msg() == 'boom'
		assert err.code == 0
		err.code
	}
	assert bad == 0

	c := g() or { err.code }
	assert c == 7
}
