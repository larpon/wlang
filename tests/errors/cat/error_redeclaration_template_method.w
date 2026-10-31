struct Box.<$T> {
	v $T
}

fn (b &Box.<$T>) get() $T {
	return b.v
}

fn (b &Box.<$T>) get() $T {
	return b.v
}

fn main() {
	b := Box.<int>{v: 1}
	println(b.get())
}
