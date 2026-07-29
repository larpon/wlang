$import './test_modules/cmpothermod' as cmpothermod

struct Pt {
	x int
	y int
}

fn main() {
	a := Pt{x: 1, y: 2}
	b := cmpothermod.Pt{x: 1, y: 2}
	// same fields, but `Pt` and `cmpothermod.Pt` are not the same type
	assert a == b
}
