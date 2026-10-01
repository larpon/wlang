struct Pt {
	x int
}

fn main() {
	p := &Pt{x: 1}
	i := 1
	ip := &i
	assert p != ip
}
