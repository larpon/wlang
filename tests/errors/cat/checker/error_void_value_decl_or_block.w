fn f() ! {
	return error('boom')
}

fn main() {
	x := f() or { err.msg() }
	println(x)
}
