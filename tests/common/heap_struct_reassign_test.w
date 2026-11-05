struct Ball {
	x f32
	y f32
}

fn test_heap_struct_reassign() {
	b := &Ball{x: 1.0, y: 2.0}
	assert b.x == 1.0

	b = &Ball{x: 10.0, y: 20.0}
	assert b.x == 10.0
	assert b.y == 20.0

	for i := 0; i < 3; i++ {
		b = &Ball{x: f32(i), y: f32(i * 2)}
	}
	assert b.x == 2.0
	assert b.y == 4.0

	cond :: true
	if cond {
		b = &Ball{x: 42.0, y: 99.0}
	}
	assert b.x == 42.0
	assert b.y == 99.0
}
