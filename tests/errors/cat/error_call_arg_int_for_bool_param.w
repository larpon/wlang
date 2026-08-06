fn flip(b bool) bool {
	return !b
}

fn main() {
	n := int(1)
	println(flip(n).str())
}
