struct Inner {
	x int
	y string
}

struct Outer {
	name  string
	inner Inner
}

fn main() {
	o := Outer{name: 'o', inner: Inner{x: 1, y: 'i'}}
	println(o)
}
