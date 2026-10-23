$test {
	w_flags: -d foo=hi
}

fn show(x $T) string {
	$if @d.foo {
		return '${@d.foo} ${x}'
	}
	return '${x}'
}

fn test_poly_fn_comptime_define() {
	$if @d.foo {
		assert show(1) == 'hi 1'
	} $else {
		assert show(1) == '1'
	}
}
