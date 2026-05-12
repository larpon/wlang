struct Ball {
	x f32
	y f32
}

fn main() {
	b := &Ball{x: 1.0, y: 2.0}
	assert b.x == 1.0

	// Reassign to a fresh heap-allocated struct at top level.
	b = &Ball{x: 10.0, y: 20.0}
	assert b.x == 10.0
	assert b.y == 20.0

	// Reassign inside a classical for loop.
	for i := 0; i < 3; i++ {
		b = &Ball{x: f32(i), y: f32(i * 2)}
	}
	assert b.x == 2.0
	assert b.y == 4.0

	// Reassign inside an if branch.
	cond := true
	if cond {
		b = &Ball{x: 42.0, y: 99.0}
	}
	assert b.x == 42.0
	assert b.y == 99.0
}
