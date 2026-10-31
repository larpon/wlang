struct Box.<$T> {
	v &$T
}

fn (b Box.<$T>) get() $T {
	return *b.v
}

fn test_deref_in_generic_struct_method_instances() {
	x := 21
	y := 1.5
	assert Box.<int>{v: &x}.get() == 21
	assert Box.<f64>{v: &y}.get() == 1.5
}
