enum En.<$T> {
	a
	b
}

struct Holder {
	e En.<int>
}

fn main() {
	h := Holder{}
	println(int(h.e))
}
