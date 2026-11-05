$import mem

fn comp() int {
	p :: mem.new.<int>()
	return *p + 42
}

c :: $run comp()

fn test_comptime_run_poly_module_fn() {
	assert c == 42
	q :: mem.new.<int>()
	assert *q + 7 == 7
}
