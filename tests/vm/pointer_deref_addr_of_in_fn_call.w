fn take_addr(p &&int) {
	assert p != nil
	assert p != 99
}

fn main() {
	x := 99
	take_addr(&x)
}
