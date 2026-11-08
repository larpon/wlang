fn fails() !int {
	return error('boom')
}

fn run() {
	n := fails()!
	println('after: ${n}')
}

fn main() {
	run()
	println('main continues')
}
