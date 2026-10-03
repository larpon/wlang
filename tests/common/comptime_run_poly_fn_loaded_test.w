$load './loaded_poly_fn.w'

c :: $run loaded_comp()
d :: $run tripled(5)

fn test_comptime_run_poly_fn_loaded() {
	assert c == 21
	assert d == 15
	// template should also instantiate, again, at runtime
	assert tripled(2) == 6
	assert tripled(1.5) == 4.5
}
