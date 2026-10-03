x :: $if @os.linux {
	$if true {
		42
	} $else {
		24
	}
} $else {
	99
}

fn test_comptime_if_expr_with_nested_comptime_if() {
	assert x == 42 || x == 99
}
