struct Res {
	v int
}

fn maybe() ?Res {
	return Res{v: 7}
}

fn main() {
	r := maybe() or { Res{v: 0} }
	assert r.v == 7
}
