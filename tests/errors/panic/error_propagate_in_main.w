fn fails() !int {
	return error('boom')
}

fn main() {
	n := fails()!
	println('after: ${n}')
}
