struct Box {
	v int
}

fn new_box(x int) &Box {
	b := &Box{
		v: x
	}
	return b
}
