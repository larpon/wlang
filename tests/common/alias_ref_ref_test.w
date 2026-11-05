struct Pt {
	x int
	y int
}

alias Pos = Pt
alias PosRef = &Pos

fn (p &Pt) sum() int {
	return p.x + p.y
}

fn take(p &Pt) int {
	return p.x
}

fn field_of_ref(r PosRef) int {
	rr :: &r
	return rr.x
}

fn test_alias_ref_ref() {
	v := Pos{x: 4, y: 5}
	r := PosRef(&v)
	rr := &r
	assert rr.sum() == 9
	assert take(*rr) == 4
	assert rr.x == 4
	assert '${rr}' == '&Pt {\n  x: 4\n  y: 5\n}'
	assert field_of_ref(r) == 4
}
