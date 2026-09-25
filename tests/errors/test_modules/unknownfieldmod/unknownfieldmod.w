pub struct Rec {
	a int
}

pub fn get(r Rec) bool {
	return r.a == 1 && !r.missing
}
