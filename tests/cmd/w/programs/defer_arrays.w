fn run() {
	ia := []int{}
	defer {
		ia << 99
		print('defer: len after push = ')
		println(ia.len)
	}
	ia << 10
	ia << 20
	print('before defer: len = ')
	println(ia.len)
}

fn main() {
	run()
	println('done')
}
