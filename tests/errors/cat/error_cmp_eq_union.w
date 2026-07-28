union Mix {
	i int
	f f64
}

fn main() {
	a := Mix{i: 1}
	b := Mix{i: 1}
	assert a == b
}
