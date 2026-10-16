fn multiply(a int, b int) int {
	return a * b
}

c :: $run multiply(6, 7)

fn test_compile_time_expr_run_with_runtime_decl_top_level() {
	println(c)
	assert c == 42
}
