struct Box {
	v int
}

fn main() {
	x := (&Box{v: 42}).v
}
