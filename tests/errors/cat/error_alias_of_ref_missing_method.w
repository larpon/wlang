struct Pt {
	x int
}

alias PtRef = &Pt

fn main() {
	p := Pt{}
	r := PtRef(&p)
	r.nope()
}
