$import './test_modules/cmpothermod' as cmpothermod

struct Pt {
	x int
	y int
}

// same returns `true` if `a` equals `b`.
pub fn same(a $T, b $T) bool {
	return a == b
}

fn main() {
	// `Pt` and `cmpothermod.Pt` have the same fields but are not the same type
	println(same(Pt{x: 1, y: 2}, cmpothermod.Pt{x: 1, y: 2}).str())
}
