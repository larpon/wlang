fn main() {
	println('before')
	x := 1
	assert x == 1, 'x must be 1'
	assert x == 2, 'x must be 2, got ${x}'
	println('after')
}
