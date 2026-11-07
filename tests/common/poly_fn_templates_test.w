fn max(a $T, b $T) $T {
	return if a > b { a } else { b }
}

fn identity(x $T) $T {
	return x
}

fn sum(xs []$T) $T
$modify {
	ti :: $typeof(T)
	if ti.kind != .primitive {
		$error('sum requires a primitive element type')
		return false
	}
	return true
} {
	s := xs[0]
	for i in 1..xs.len {
		s = s + xs[i]
	}
	return s
}

fn pick_first(a $T, b $T) $T
$modify {
	return $typeof(T).kind == .primitive
} {
	return a
}

fn test_poly_fn_templates() {
	assert max(1, 2) == 2
	assert max(4, 3) == 4
	assert max(0.5, 1.5) == 1.5
	assert identity(42) == 42
	assert identity('hi') == 'hi'
	assert identity.<int>(41) == 41
	xs := [1, 2, 3]
	assert sum(xs) == 6
	fs := [0.5, 1.5]
	assert sum(fs) == 2.0
	assert pick_first(9, 8) == 9
}
