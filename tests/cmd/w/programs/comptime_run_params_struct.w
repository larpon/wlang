@[params]
struct Opts {
	w int = 5
	h int = 9
}

fn area(o Opts) int {
	return o.w * o.h
}

fn main() {
	a :: $run area()
	b :: $run area(w: 3)
	println(a.str())
	println(b.str())
	assert a == 45
	assert b == 27
}
