fn b() int {
	return c()
}

fn c() int {
	return 42
}

fn test_decl_order_fn_ref_outside_main() {
	assert b() == 42
}
