union Nr {
	i int
	f f32
}

fn main() {
	n1 := Nr{i: 42}
	n2 := Nr{...n1}
	assert n2.i == 42
}
