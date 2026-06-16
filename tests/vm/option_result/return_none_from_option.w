fn f(b bool) ?int {
	if b {
		return 1
	}
	return none
}

fn main() {
	x := f(true) or { 0 }
	assert x == 1
}
