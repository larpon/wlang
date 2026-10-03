struct Inner {
	v int = 7
	w int
}

struct Outer {
	inner Inner
	n     int = 5
}

struct Deep {
	outer Outer
}

fn test_nested_struct_field_defaults() {
	o := Outer{}
	assert o.inner.v == 7
	assert o.inner.w == 0
	assert o.n == 5

	explicit := Outer{
		inner: Inner{}
	}
	assert explicit.inner.v == 7

	d := Deep{}
	assert d.outer.inner.v == 7
	assert d.outer.n == 5

	over := Outer{
		inner: Inner{
			v: 1
		}
	}
	assert over.inner.v == 1
}
