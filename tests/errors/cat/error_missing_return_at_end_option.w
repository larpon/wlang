fn find(a int) ?int {
	if a > 0 {
		return a
	}
}

fn main() {
	println(find(0) or { -1 })
}
