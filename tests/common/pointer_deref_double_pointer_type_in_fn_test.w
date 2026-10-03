// Tests that &&Type parses as a valid parameter type (double pointer deref).
fn foo(x &&int) {}

fn test_pointer_deref_double_pointer_type_in_fn() {
	a := 42
	pa := &a
	foo(&pa)
}
