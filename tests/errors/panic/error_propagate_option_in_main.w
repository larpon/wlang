fn maybe() ?int {
	return none
}

fn main() {
	n := maybe()?
	println('after: ${n}')
}
