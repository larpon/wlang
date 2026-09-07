pub struct Counter {
	count int
}

pub fn new_counter() &Counter {
	return &Counter{}
}

pub fn (ownmod &Counter) inc() {
	c :: ownmod.count
	println('${c}')
}
