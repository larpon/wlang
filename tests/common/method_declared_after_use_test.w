// test `$run` code using types declared *after* the `$run` itself
fn test_method_declared_after_use() {
	assert from_init == 3
	assert from_run == 3
}

from_init := make()
from_run :: $run make()

fn make() int {
	s := &Counter{
		n: 1
	}
	return s.get()
}

struct Counter {
	n int
}

fn (c &Counter) get() int {
	return c.n + one() + base
}

fn one() int {
	return 1
}

base :: 1
