fn double(n int) int {
	return n * 2
}

fn shout(s string) {}

struct Counter {
	n int
}

fn (c &Counter) add(n int) int {
	return c.n + n
}

fn spawn_twice(v $T) $T {
	t := spawn double_it(v)
	return t.wait()
}

fn double_it(v $T) $T {
	return v * 2
}

fn echo(v $T) $T {
	return v
}

fn spawn_void(v $T) {
	t := spawn shout(v)
	t.wait()
}

fn spawn_thread_of(v $T) thread $T {
	return spawn double_it(v)
}

fn test_spawn_in_poly_fn() {
	assert spawn_twice(21) == 42
	assert spawn_twice(1.5) == 3.0

	t := spawn double_it(21)
	assert t.wait() == 42
	t2 := spawn echo('ab')
	assert t2.wait() == 'ab'

	spawn_void('hi')

	t3 := spawn_thread_of(50)
	assert t3.wait() == 100

	t4 := spawn double(3)
	assert t4.wait() == 6

	c := Counter{n: 40}
	t5 := spawn c.add(2)
	assert t5.wait() == 42

	t6 := spawn double(20)
	assert wait_for(t6) == 40
}

fn wait_for(t $T) int {
	return t.wait()
}
