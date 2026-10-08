fn f() int {
	return 5
}

fn g() !int {
	x := f()!
	return x
}

fn main() {
	println(g() or { 0 })
}
