n :: $run pick()

fn pick() int {
	return 11
}

fn test_decl_order_comptime_run() {
	assert n == 11
}
