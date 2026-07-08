// A variadic parameter is a read-only view; pushing to it is rejected.
fn f(xs ...int) int {
	xs << 99
	return xs.len
}

fn main() {
	println(f(1, 2, 3).str())
}
