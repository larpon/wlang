fn square(n int) int {
	return n * n
}

fn shout(s string) {}

struct Ops {
	op fn (int) int
}

fn test_spawn_fn_value() {
	f :: square
	t := spawn f(4)
	assert t.wait() == 16

	ops := Ops{op: square}
	t2 := spawn ops.op(5)
	assert t2.wait() == 25

	g :: shout
	t3 := spawn g('hi')
	t3.wait()
}
