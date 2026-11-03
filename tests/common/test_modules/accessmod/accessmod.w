pub fn answer() int {
	return 42
}

fn secret() int {
	return 99
}

pub struct Box {
	v int
}

pub fn make_box(v int) Box {
	return Box{v: v}
}

pub fn (b &Box) value() int {
	return b.peek()
}

fn (b &Box) peek() int {
	return b.v
}
