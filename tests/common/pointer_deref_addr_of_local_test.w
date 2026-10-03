fn test_pointer_deref_addr_of_local() {
	x := 42
	y := &x
	// y is a pointer (heap address), so it should not be nil and not equal to 42
	assert y != nil
	assert u64(y) != 42
}
