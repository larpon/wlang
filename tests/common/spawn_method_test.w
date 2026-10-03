struct Adder {
	base int
}

fn (a Adder) plus(n int) int {
	return a.base + n
}

fn (a &Adder) plus_ref(n int) int {
	return a.base + n
}

fn test_spawn_method() {
	a := Adder{base: 100}
	t := spawn a.plus(5)
	assert t.wait() == 105

	r := &Adder{base: 7}
	t2 := spawn r.plus_ref(3)
	assert t2.wait() == 10
}
