use_x :: true
use_y :: true

aa :: 40.0
bb :: 2.0

fn min(a f64, b f64) f64 {
	if a < b {
		return a
	}
	return b
}

fn add(a f64, b f64) string {
	$if use_x && use_y && min(aa, bb) > 40 {
		$load '../parser/loaded.w'
		return loaded()
	}
	return 'a+b ${a + b}'
}

fn test_compile_time_if_stmt_call_fn_with_main() {
	c :: add(40, 2)
	println(c)
	assert c == 'a+b 42.0'
}
