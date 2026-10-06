use_math :: false

$if use_math {
	$import math
}

fn get_value() f64 {
	$if use_math {
		return math.pi
	} $else {
		return 42.0
	}
}

fn test_compile_time_if_else_top_level_import_with_main() {
	v :: get_value()
	println(v)
	assert v == 42.0
}
