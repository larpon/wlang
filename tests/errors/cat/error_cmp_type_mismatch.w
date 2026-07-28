struct Foo {
	x int
}

struct Bar {
	x int
}

fn main() {
	f := Foo{x: 1}
	b := Bar{x: 1}
	assert f == b
}
