fn take_addr(p &&int) {
	assert p != nil
	assert u64(p) != 99
}

fn main() {
	x := 99
	px := &x
	take_addr(&px)
}
