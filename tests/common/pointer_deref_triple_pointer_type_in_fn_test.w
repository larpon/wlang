$test {
	compare: false // prints memory addresses
}

// Tests that &&&Type parses as a valid parameter type (triple pointer deref).
fn foo(x &&&int) {
	println(x)
}

fn test_pointer_deref_triple_pointer_type_in_fn() {
	a := 42
	pa := &a
	ppa := &pa
	foo(&ppa)
}
