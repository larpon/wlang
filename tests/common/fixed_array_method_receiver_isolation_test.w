fn (fs [3]int) bump_first() int {
	fs[0] = 99
	return fs[0]
}

fn test_fixed_array_method_receiver_isolation() {
	a := [3]int{10, 20, 30}
	inside := a.bump_first()
	assert inside == 99
	// Receiver was passed by value (cloned in `call`), so `a` is untouched.
	assert a[0] == 10
	assert a[1] == 20
	assert a[2] == 30
}
