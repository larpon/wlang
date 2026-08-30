fn give(v $T) T {
	return v
}

fn main() {
	x := give(undefined_thing)
	println(x)
}
