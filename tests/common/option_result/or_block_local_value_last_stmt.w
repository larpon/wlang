fn f() !int {
	return 5
}

fn main() {
	n :: f() or {
		c :: err.code
		c
	}
	assert n == 5
}
