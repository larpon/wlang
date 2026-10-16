fn add(a int, b int) int {
	return a + b
}

fn test_compile_time_expr_run_inside_main() {
	c :: $run add(40, 2)
	println(c)
	assert c == 42
}
