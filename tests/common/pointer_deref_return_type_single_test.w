fn foo(x int) &int {
	return &x
}

fn test_pointer_deref_return_type_single() {
	r := foo(42)
	assert u64(r) != 42
}
