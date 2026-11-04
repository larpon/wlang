enum Color {
	red
	green
	blue
}

fn test_array_init_enum() {
	a := []Color{len: 3, init: .blue}
	assert a.len == 3
	assert a[0] == .blue
	assert a[2] == .blue

	// No `init:` so default value should be *first* declared enum field
	d := []Color{len: 2}
	assert d[0] == .red
	assert d[1] == .red
}
