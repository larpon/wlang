fn run() {
	println('start')
	$if false {
	} $else {
		defer {
			println('else-branch defer')
		}
	}
	$if true {
		defer {
			println('then-branch defer')
		}
	} $else {
	}
	println('end')
}

fn main() {
	run()
}
