struct Foo {
	val int
}

fn main() {
	if true {
		f := Foo{val: 5}
		assert f.val == 5
	}
}
