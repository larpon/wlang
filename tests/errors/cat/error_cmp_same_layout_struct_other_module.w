$import './test_modules/cmpsamemod' as cmpsamemod

struct Pt {
	x int
	y int
}

fn main() {
	a := Pt{x: 1, y: 2}
	b := cmpsamemod.Pt{x: 1, y: 2}
	// same fields, but `Pt` and `cmpsamemod.Pt` are not the same type
	assert a == b
}
