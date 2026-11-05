struct Pt {
	x int
	y int
}

fn (a &Pt) < (b &Pt) bool {
	return a.x * a.x + a.y * a.y < b.x * b.x + b.y * b.y
}

fn smaller(a $T, b $T) $T {
	if a < b {
		return a
	}
	return b
}

fn test_poly_fn_user_op_lt() {
	p := Pt{x: 1, y: 2}
	q := Pt{x: 3, y: 4}
	m :: smaller(p, q)
	assert m.x == 1
	assert m.y == 2
	assert smaller(q, p).x == 1
	assert smaller(2, 1) == 1
	assert smaller(1.5, 2.5) == 1.5
}
