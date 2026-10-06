use_math :: true

$if use_math {
	$import math
}

fn add(a f64, b f64) f64 {
	$if use_math {
		return math.pi
	}
	return a + b
}

fn test_compile_time_if_stmt_with_main() {
	c :: add(40, 2)
	println(c)
	assert c == math.pi
}
