struct Inner {
	n int
}

struct Outer {
	inner Inner
}

calls := 0

fn (i &Inner) work(d int) int {
	calls = calls + 1
	return i.n + d
}

fn test_nested_receiver_method_call() {
	o := Outer{
		inner: Inner{
			n: 5
		}
	}
	assert o.inner.work(1) == 6
	assert calls == 1

	t := spawn o.inner.work(2)
	assert t.wait() == 7
	assert calls == 2
}
