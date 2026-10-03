struct Inner {
	x int
}

struct Outer {
	inner Inner
}

fn main() {
	a := Outer{inner: Inner{x: 1}}
	b := a
	b.inner.x = 99
	assert a.inner.x == 1
	assert b.inner.x == 99
}
