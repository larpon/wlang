fn take_addr(p &&int) {
	assert p != nil
	assert u64(p) != 99
}

fn test_pointer_deref_addr_of_in_fn_call() {
	x := 99
	px := &x
	take_addr(&px)
}
