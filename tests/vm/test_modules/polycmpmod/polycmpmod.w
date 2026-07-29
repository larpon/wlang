pub struct Pt {
	x int
	y int
}

pub fn same(a $T, b $T) bool {
	return a == b
}

pub fn same_pt(a Pt, b Pt) bool {
	return a == b
}

pub enum Color {
	red
	green
	blue
}
