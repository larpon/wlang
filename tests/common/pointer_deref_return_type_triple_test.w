fn foo(x &&&int) &&&int {
	return x
}

fn test_pointer_deref_return_type_triple() {
	a := 42
	pa := &a
	ppa := &pa
	r := foo(&ppa)
	assert r != nil
	assert u64(r) != 42
}
