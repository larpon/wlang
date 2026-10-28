// w:fmt off
struct St {
	f1 int
	f2 string
}

fn main() {
	st1 := St{f1: 1, f2: 'x'}
	st2 := St{f1: 2, ...st1}
	assert st2.f1 == 2
}
