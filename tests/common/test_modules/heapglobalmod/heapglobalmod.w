pub struct Gen {
	x u32 = 7
}

g := &Gen{}

pub fn get() u32 {
	return g.x
}
