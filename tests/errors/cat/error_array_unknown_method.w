fn (r []rune) count() int {
	return r.len
}

fn main() {
	y := [1, 2, 3]
	n := y.count()
	println(n)
}
