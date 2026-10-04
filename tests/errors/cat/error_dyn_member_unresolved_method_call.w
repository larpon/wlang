struct Foo {
	n int
}

fn (f &Foo) b() int {
	return f.n + 2
}

fn main() {
	foo := Foo{n: 40}
	println(foo.$('b')())
}
