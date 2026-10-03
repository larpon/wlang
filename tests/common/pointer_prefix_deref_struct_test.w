struct Cell {
	v   int
	tag int
}

fn test_pointer_prefix_deref_struct() {
	c := &Cell{v: 1, tag: 100}
	assert c.v == 1
	assert c.tag == 100

	// Overwrite whole struct via `*c = ...`
	*c = Cell{v: 7, tag: 9}
	assert c.v == 7
	assert c.tag == 9

	// Overwrite again with different values
	*c = Cell{v: -1, tag: 1234}
	assert c.v == -1
	assert c.tag == 1234
}
