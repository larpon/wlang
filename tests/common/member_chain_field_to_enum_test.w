enum Color {
	red
	green
	blue
}

struct Inner {
	c Color
}

struct Mid {
	inner Inner
}

struct Outer {
	mid Mid
}

fn test_member_chain_field_to_enum() {
	o := Outer{mid: Mid{inner: Inner{c: Color.green}}}
	assert o.mid.inner.c == Color.green
}
