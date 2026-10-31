struct Pt {
	x int
	y int
}

fn pt_at(p &Pt) Pt {
	return *p
}

fn test_member_of_dereferenced_value() {
	p := Pt{x: 1, y: 2}
	r := &p
	assert (*r).x == 1
	assert (*r).y + (*r).x == 3
	assert pt_at(r).y == 2
	mm := #[string]#[string]int{}
	mm['a']['b'] = 3
	assert mm['a']['b'] == 3
	assert mm['a'].len == 1
}
