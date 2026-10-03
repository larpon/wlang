fn double(v $T) $T {
	return v + v
}

fn quad(v $T) $T {
	return double(double(v))
}

fn only_via_template() int {
	return 4
}

fn boost(v $T) $T {
	return v + only_via_template()
}

fn first(a $T, b $T) $T
$modify {
	ti := $typeof(T)
	if ti.kind != .primitive {
		$error('first requires a primitive type')
		return false
	}
	return true
} {
	return a
}

fn comptime_value() int {
	return quad(10) + boost(1) + first.<int>(2, 3)
}

baked :: $run comptime_value()

fn test_comptime_run_poly_fn_with_modifiy() {
	assert baked == 47
	// same templates should also work again at runtime
	assert double(5) == 10
	assert double(1.5) == 3.0
	assert quad(2) == 8
	println('ok')
}
