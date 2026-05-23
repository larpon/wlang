fn run(cond bool) {
	println('before if')
	if cond {
		println('inside if (before defer)')
		defer {
			println('inside if (defer)')
		}
		println('inside if (after defer)')
	}
	println('after if')
}

fn main() {
	println('--- cond=true ---')
	run(true)
	println('--- cond=false ---')
	run(false)
}
