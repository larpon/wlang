fn maybe() ?int {
	return none
}

fn wrap() ?int {
	return maybe()! + 1
}

fn main() {
	println(wrap() or { 0 })
}
