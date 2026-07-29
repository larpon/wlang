$import './test_modules/cmpsamemod' as cmpsamemod

struct Pt {
	x int
	y int
}

// same returns `true` if `a` equals `b`.
pub fn same(a $T, b $T) bool {
	return a == b
}

fn main() {
	// `Pt` and `cmpsamemod.Pt` have the same fields but are not the same type
	println(same(Pt{x: 1, y: 2}, cmpsamemod.Pt{x: 1, y: 2}).str())
}
