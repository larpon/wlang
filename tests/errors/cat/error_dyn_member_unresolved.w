struct Pt {
	x int
}

fn main() {
	p := Pt{x: 1}
	v := p.$(f.name)
	_ = v
}
