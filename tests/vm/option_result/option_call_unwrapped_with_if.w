struct Res {
	v int
}

fn maybe() ?Res {
	return Res{v: 1}
}

fn main() {
	if r := maybe() {
		x := r.v
		assert x == 1
	}
}
