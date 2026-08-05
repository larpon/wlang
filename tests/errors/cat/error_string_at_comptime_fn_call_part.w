fn f() int {
	return 1
}

fn main() {
	s := 'f is ${f()}'@comptime
	println(s)
}
