$import './test_modules/cmpothermod' as cmpothermod

struct Pt {
	x int
	y int
}

fn main() {
	a := Pt{x: 1, y: 2}
	b := cmpothermod.Pt{name: 'hi', flag: true}
	assert a == b
}
