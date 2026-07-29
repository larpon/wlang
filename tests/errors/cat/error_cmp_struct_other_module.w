$import './test_modules/cmpothermod' as cmpothermod

struct Pt {
	name string
	flag bool
}

fn main() {
	a := Pt{name: 'hi', flag: true}
	b := cmpothermod.Pt{x: 1, y: 2}
	assert a == b
}
