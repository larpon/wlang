fn f() int {
	assert 1 == 2
	return 7
}

fn main() {
	x := f()
	println('continued x=${x}') // this should never print
}
