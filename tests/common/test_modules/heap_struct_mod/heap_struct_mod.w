pub struct Box {
	v int
}

pub fn new_box(x int) &Box {
	b :: &Box{
		v: x
	}
	return b
}
