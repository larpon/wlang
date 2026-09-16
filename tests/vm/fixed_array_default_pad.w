$import './test_modules/fixedarraymod' as fixedarraymod

struct Pt {
	x int
	y int = 3
}

alias Al = Pt

union Un {
	i int
	f f64
}

fn main() {
	al := [2]Al{}
	assert al[0].y == 3

	u := [2]Un{}
	assert u[0].i == 0

	r := [2]&Pt{}
	assert r[0] == nil

	assert fixedarraymod.local_struct_pad() == 5
}
