pick :: $if !@d.w_never_defined {
	fn pick() int {
		return 1
	}
} $else {
	fn pick() int {
		return 2
	}
}

fn main() {
	println(pick())
}
