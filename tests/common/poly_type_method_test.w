struct Box.<$T> {
	v $T
}

fn (b Box.<$T>) get() $T {
	return b.v
}

fn (b &Box.<$T>) set(v $T) {
	b.v = v
}

fn test_poly_type_method() {
	b := Box.<int>{v: 42}
	assert b.get() == 42
	b.set(7)
	assert b.get() == 7

	bs := Box.<string>{v: 'hi'}
	assert bs.get() == 'hi'
}
