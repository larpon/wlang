fn run() {
	println('fn start')
	if true {
		defer {
			println('scoped defer (block exit)')
		}
		defer(fn) {
			println('fn defer (function exit)')
		}
		println('end of if-block')
	}
	println('after if-block')
}

fn main() {
	run()
	println('after run()')
}
