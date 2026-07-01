fn run(early bool) int {
	defer {
		println('outer defer')
	}
	defer {
		println('inner defer')
	}
	if early {
		println('early return path')
		return 1
	}
	println('fall-through path')
	return 2
}

fn main() {
	println('case early:')
	println(run(true))
	println('case fall:')
	println(run(false))
}
