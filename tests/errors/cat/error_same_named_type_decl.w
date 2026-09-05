$import './test_modules/cmpothermod' as cmpothermod

struct Pt {
	x int
	y int
}

fn main() {
	a :Pt: cmpothermod.Pt{x: 5, y: 6}
	println(a.x)
}
