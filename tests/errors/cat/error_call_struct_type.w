struct Pt {
	x int
}

fn main() {
	p := Pt{x: 1}
	v := Pt(p)
	_ = v
}
