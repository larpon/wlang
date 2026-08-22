code :: 81

fn code(v int) int {
	return v * 2
}

fn take(n int) int {
	return n + 1
}

fn main() {
	println('${code(5)}')
	println('${take(code)}')
}
