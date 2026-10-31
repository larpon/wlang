struct Point {
	x int
}

struct Box.<$T> {
	v &$T
}

fn (b Box.<$T>) get() $T {
	return *b.v
}

fn test_str_of_generic_method_call_result() {
	p := Point{x: 3}
	bp := Box.<Point>{v: &p}
	assert '${bp.get()}' == 'Point {\n  x: 3\n}'
}
