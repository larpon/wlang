pub struct Pt {
	x int
}

pub fn (a &Pt) == (b &Pt) bool {
	return a.x == b.x
}

pub fn mk(x $T) Pt {
	return Pt{
		x: int(x)
	}
}
