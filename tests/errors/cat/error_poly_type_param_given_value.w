struct Box.<$T> {
	v $T
}

fn main() {
	b := Box.<3>{}
	println(b)
}
