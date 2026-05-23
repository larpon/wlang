union UU {
	f1 int
}

fn main() {
	a := UU{f1: 1}
	b := a
	b.f1 = 99
	assert a.f1 == 1
	assert b.f1 == 99
}
