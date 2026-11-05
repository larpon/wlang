fn f() !int {
	return 1
}

fn main() {
	n :: f() or { panic('boom') }
	assert n == 1
}
