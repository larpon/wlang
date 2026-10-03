struct Box {
	x int
}

fn pass_box(b &Box) {}

fn test_heap_struct_survives_pass_as_argument_call() {
	a := &Box{x: 1}
	b := &Box{x: 2}
	c := &Box{x: 3}
	for i := 0; i < 50; i++ {
		pass_box(a)
		pass_box(b)
		pass_box(c)
	}
	assert a.x == 1
	assert b.x == 2
	assert c.x == 3
}
