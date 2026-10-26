struct CodeFnPoint {
	x int
}

fn (p &CodeFnPoint) method_name() string {
	return @code.fn
}

fn outer_name() string {
	return @code.fn
}

fn test_code_fn_in_fn() {
	assert @code.fn == 'test_code_fn_in_fn'
	assert outer_name() == 'outer_name'
}

fn test_code_fn_in_method() {
	p := CodeFnPoint{}
	assert p.method_name() == 'method_name'
}

fn test_code_fn_in_fn_literal() {
	f := fn() string {
		return @code.fn
	}
	assert f() == 'f'
}

fn test_code_fn_interpolated() {
	assert '[${@code.fn}]' == '[test_code_fn_interpolated]'
}
