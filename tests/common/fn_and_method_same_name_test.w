struct Foo {
	n int
}

fn show(f Foo) int {
	return f.n
}

fn (f Foo) show() int {
	return show(f) + 1
}

fn (f Foo) println() string {
	println('method println: ${f.n}')
	return '${f.n}'
}

fn (f Foo) down() int {
	if f.n <= 0 {
		return 0
	}
	g := Foo{n: f.n - 1}
	return g.down() + 1
}

fn fac(n int) int {
	if n <= 1 {
		return 1
	}
	return n * fac(n - 1)
}

fn test_fn_and_method_same_name() {
	f := Foo{n: 7}
	assert show(f) == 7
	assert f.show() == 8
	assert f.println() == '7'
	assert f.down() == 7
	assert fac(5) == 120
	println('${show(f)} ${f.show()} ${f.down()} ${fac(5)}')
}
