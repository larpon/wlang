struct Counter {
	n int
}

fn (c &Counter) pick(a $T, b $T) $T {
	if c.n > 0 {
		return a
	}
	return b
}

struct Box.<$T> {
	v $T
}

fn (b &Box.<$T>) get() $T {
	return b.v
}

fn comp() int {
	ct := Counter{n: 4}
	m := ct.pick(12, 100)
	b := Box.<int>{v: 5}
	return m + b.get()
}

c :: $run comp()

fn test_comptime_run_poly_method() {
	assert c == 17
	rb := Box.<int>{v: 6}
	assert rb.get() == 6
	rc := Counter{n: 0}
	assert rc.pick(7, 8) == 8
}
