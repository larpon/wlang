pub struct Box.<$T> {
	v $T
}

pub fn (b Box.<$T>) get() $T {
	return b.v
}

pub struct Wrap {
	data &void
}

pub fn (w Wrap) to() $T {
	return $to.<T>(w.data)
}
