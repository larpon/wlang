union Mix {
	i int
	f f64
}

fn main() {
	a := []Mix{}
	a << Mix{i: 1}
	assert Mix{i: 1} in a
}
