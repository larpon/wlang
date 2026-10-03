struct Inner {
	x int
}

struct Outer {
	inner Inner
}

fn test_nested_struct_value_copy() {
	a := Outer{inner: Inner{x: 1}}
	b := a
	b.inner.x = 99
	assert a.inner.x == 1
	assert b.inner.x == 99
}
