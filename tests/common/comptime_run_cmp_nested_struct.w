struct Inner {
	v int
}

struct Outer {
	i Inner
	n int
}

fn comp() int {
	a :: Outer{i: Inner{v: 1}, n: 2}
	b :: Outer{i: Inner{v: 1}, n: 2}
	if a == b {
		return 1
	}
	return 0
}

c :: $run comp()

fn main() {
	assert c == 1
	x :: Outer{i: Inner{v: 3}, n: 4}
	y := Outer{i: Inner{v: 3}, n: 5}
	assert !(x == y)
	assert x.i == y.i
}
