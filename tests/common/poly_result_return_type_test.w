struct Box {
	v int
}

fn pick(v $T) !$T {
	return v
}

fn pick_or_fail(v $T, fail bool) !$T {
	if fail {
		return error('nope')
	}
	return v
}

fn maybe(v $T, some bool) ?$T {
	if some {
		return v
	}
	return none
}

fn (b &Box) get(v $T) !$T {
	return v
}

fn run() ! {
	y := pick('str')!
	assert y == 'str'
}

fn test_poly_result_return_type() {
	x := pick(3) or { 0 }
	assert x == 3
	run() or { panic(err.msg()) }
	f := pick_or_fail(7, true) or { -1 }
	assert f == -1
	g := pick_or_fail(7, false) or { -1 }
	assert g == 7
	m := maybe(1.5, true) or { 0.0 }
	assert m == 1.5
	n := maybe(1.5, false) or { 0.0 }
	assert n == 0.0
	b := &Box{v: 1}
	bg := b.get(9) or { 0 }
	assert bg == 9
	println('ok')
}
