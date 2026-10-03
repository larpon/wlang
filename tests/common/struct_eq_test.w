struct Pt {
	x int
	y int
}

struct Wrap {
	p Pt
	s string
}

fn make_pt(x int) Pt {
	return Pt{x: x, y: 2}
}

fn test_struct_eq() {
	a := Pt{x: 1, y: 2}
	b := Pt{x: 1, y: 2}
	c := Pt{x: 9, y: 2}
	assert a == b
	assert a != c
	assert !(a == c)

	assert make_pt(1) == a
	assert make_pt(3) != a
	w1 := Wrap{p: a, s: 'hi'}
	w2 := Wrap{p: b, s: 'hi'}
	assert w1 == w2
	assert w1.p == w2.p
	if a == b && w1 == w2 {
		println('equal')
	}
}
