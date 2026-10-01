fn fail() !int {
	return error('boom')
}

fn main() {
	x := fail() or { panic(err) }
	println(x)
}
