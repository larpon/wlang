fn loop_defer() int {
	x := 0
	for i := 0; i < 3; i++ {
		defer(fn) {
			println('fn defer fired')
			x = x + 100
		}
		print('iter ')
		println(i)
		x = x + 1
	}
	print('return value: ')
	println(x)
	return x
}

fn main() {
	r := loop_defer()
	print('after fn, returned: ')
	println(r)
	// Note: r == 3 (snapshot before defer mutated x to 103).
}
