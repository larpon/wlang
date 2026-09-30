enum En.<$T> {
	a
	b
}

struct PolyEnumField {
	e En.<int>
}

fn main() {
	h := PolyEnumField{}
	println(int(h.e))
}
