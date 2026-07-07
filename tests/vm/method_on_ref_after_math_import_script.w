$import math

struct GS {
	f1 int
}

fn (s &GS) plain_get() int {
	return s.f1
}

fn helper() {
	s := &GS{f1: 4}
	r := s.plain_get()
	assert r == 4
}

fn main() {
	helper()
	assert math.pi > 3.0
}
