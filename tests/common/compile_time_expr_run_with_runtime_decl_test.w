fn add(a int, b int) int {
	return a + b
}

fn test_compile_time_expr_run_with_runtime_decl() {
	c :: $run add(20, 22)
	println(c)
	assert c == 42
}
