use_math :: false

fn add(a f64, b f64) f64 {
	$if use_math {
		return 99.0
	} $else {
		return a + b
	}
}

fn test_compile_time_if_else_stmt_with_main() {
	c :: add(40, 2)
	println(c)
	assert c == 42
}
