use_x :: true
use_y :: true

$if use_x && use_y {
	$load '../parser/loaded.w'
}

fn test_compile_time_if_stmt_nested_top_level_with_main() {
	c := 'lol'
	$if use_x && use_y {
		c = loaded()
	}
	println(c)
	assert c == 'loaded'
}
