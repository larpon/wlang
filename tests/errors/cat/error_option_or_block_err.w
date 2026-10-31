fn find(n int) ?int {
	if n > 0 {
		return n
	}
	return none
}

fn main() {
	x := find(0) or {
		println(err)
		-1
	}
	println(x)
}
