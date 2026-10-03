$import mem

fn comp_a() int {
	p := mem.new.<int>()
	return *p + 1
}

fn comp_b() int {
	q := mem.new.<i64>()
	return int(*q) + 2
}

a :: $run comp_a()
b :: $run comp_b()

fn test_comptime_run_poly_module_fn_multi() {
	assert a == 1
	assert b == 2
	r := mem.new.<f64>()
	assert *r == 0.0
}
