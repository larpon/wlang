struct Boxy {
	x int
}

fn describe(a $T) int {
	$if $typeof(T).kind == TypeInfoKind.struct {
		return a.x
	} $else $if $typeof(T).kind == TypeInfoKind.primitive || $typeof(T).kind == TypeInfoKind.rune {
		return a + 1
	} $else {
		return 0
	}
}

fn test_poly_fn_comptime_if() {
	b := Boxy{x: 41}
	assert describe(b) == 41
	assert describe(1) == 2
	println('${describe(b)} ${describe(41)}')
}
