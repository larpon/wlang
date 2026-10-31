struct Point {
	x int
	y int
}

struct Box.<$T> {
	v &$T
}

fn (b Box.<$T>) get() $T {
	r :: *b.v
	return r
}

fn test_local_in_generic_struct_method_instances() {
	p := Point{x: 3, y: 6}
	a := [1, 2, 3]
	bp := Box.<Point>{v: &p}
	ba := Box.<[]int>{v: &a}
	assert bp.get().y == 6
	assert ba.get() == [1, 2, 3]
}
