struct St {
	v int
}

fn f() !St {
	return St{v: 1}
}

fn main() {
	s :: f() or {
		println(0)
		St{v: 9}
	}
	assert s.v == 1
}
