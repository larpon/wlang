struct Inner {
	value int
}

struct Outer {
	inner Inner
}

fn main() {
	o := Outer{inner: Inner{value: 42}}
	println(o.inner.value)
	o.inner.value = 100
	println(o.inner.value)
}
