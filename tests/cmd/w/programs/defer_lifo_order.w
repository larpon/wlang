fn run() {
	defer {
		println('first registered')
	}
	defer {
		println('second registered')
	}
	defer {
		println('third registered')
	}
	println('body done')
}

fn main() {
	run()
}
