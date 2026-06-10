enum Color {
	red
	green
	blue
}

fn main() {
	a := []Color{len: 3, init: Color.blue}
	assert a.len == 3
	assert a[0] == Color.blue
	assert a[2] == Color.blue

	// No `init:` so default value should be *first* declared enum field
	d := []Color{len: 2}
	assert d[0] == Color.red
	assert d[1] == Color.red
}
