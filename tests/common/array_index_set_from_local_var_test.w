struct Pt {
	x int
	y int
}

fn modify(a &[]Pt) {
	p := a[0]
	p.x = 99
	a[0] = p
}

fn test_array_index_set_from_local_var() {
	a := [Pt{x: 1, y: 2}, Pt{x: 3, y: 4}]
	modify(&a)
	assert a[0].x == 99
}
