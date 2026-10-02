pub struct Gen {
	x u32
}

pub fn (g &Gen) next() u32 {
	g.x++
	return g.x
}

pub struct OwnTwice {
	x u32
}

pub fn (o &OwnTwice) next() u32 {
	return 1
}

pub fn (o &OwnTwice) twice() u32 {
	return 42
}
