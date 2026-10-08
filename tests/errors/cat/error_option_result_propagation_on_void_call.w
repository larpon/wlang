fn f() {}

fn g() !int {
	f()!
	return 1
}

fn main() {
	println(g() or { 0 })
}
