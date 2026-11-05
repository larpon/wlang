struct St {
	v int
}

fn (s St) double() int {
	return s.v * 2
}

fn f(ok bool) !St {
	if ok {
		return St{v: 5}
	}
	return error('boom', code: 1)
}

fn main() {
	ok_v :: f(true) or { St{v: 7} }.v
	bad_v :: f(false) or { St{v: 7} }.v
	assert ok_v == 5
	assert bad_v == 7

	ok_d :: f(true) or { St{v: 7} }.double()
	bad_d :: f(false) or { St{v: 7} }.double()
	assert ok_d == 10
	assert bad_d == 14
}
