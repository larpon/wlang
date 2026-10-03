struct Cell {
	v   int
	tag int
}

fn test_pointer_prefix_deref() {
	c := &Cell{v: 1, tag: 100}
	assert c.v == 1
	assert c.tag == 100

	*c = Cell{v: 42, tag: 200}
	assert c.v == 42
	assert c.tag == 200
}
