struct Foo {
	a int
}

fn main() {
	if &Foo{a: 1} != nil {
		println('non nil')
	}
}
