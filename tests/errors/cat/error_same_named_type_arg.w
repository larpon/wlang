$import './test_modules/cmpothermod' as cmpothermod

struct Pt {
	x int
	y int
}

fn take(p Pt) int {
	return p.x
}

fn main() {
	println(take(cmpothermod.Pt{x: 1, y: 2}))
}
