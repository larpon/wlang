pub struct Box.<$T> {
	v $T
}

pub fn (b Box.<$T>) get() $T {
	return b.v
}
