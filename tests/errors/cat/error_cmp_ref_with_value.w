struct Pt {
	x int
}

fn main() {
	p := &Pt{x: 1}
	v := Pt{x: 1}
	assert p != v
}
