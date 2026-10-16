fn add(a int, b int) int {
	return a + b
}

c :: $run add(40, 2)

fn test_compile_time_expr_run_outside_main() {
	println(c)
	assert c == 42
}
