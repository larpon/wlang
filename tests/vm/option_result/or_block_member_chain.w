struct St {
	v int
}

fn (s St) double() int {
	return s.v * 2
}

fn f() !St {
	return St{v: 5}
}

fn main() {
	d := f() or { St{v: 0} }.double()
	n := f() or { St{v: 0} }.v
	assert d == 10
	assert n == 5
}
