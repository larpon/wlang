$import './test_modules/fixedarraymod' as fixedarraymod

struct Pt {
	x int
	y int = 3
}

enum Side {
	left  = 5
	right = 9
}

enum Plain {
	a
	b
}

alias Al = Pt

union Un {
	i int
	f f64
}

fn test_fixed_array_default_pad() {
	e := [2]Side{}
	assert e[0] == Side.left
	assert int(e[1]) == 5
	p := [2]Plain{}
	assert p[0] == Plain.a
	assert int(p[1]) == 0

	n := [2][2]Pt{}
	assert n[1][1].x == 0
	assert n[1][1].y == 3
	d := [2][2][2]Pt{}
	assert d[1][1][1].y == 3
	ne := [2][2]Side{}
	assert ne[1][1] == Side.left

	al := [2]Al{}
	assert al[0].y == 3

	u := [2]Un{}
	assert u[0].i == 0

	r := [2]&Pt{}
	assert r[0] == nil

	da := [2][]int{}
	assert da[0].len == 0

	assert fixedarraymod.local_struct_pad() == 5
	assert fixedarraymod.local_enum_pad() == 5
	assert fixedarraymod.nested_local_struct_pad() == 4
}
