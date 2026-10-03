fn add(a int, b int) int {
	return a + b
}

fn noop() {}

fn first_of(ts []thread int) int {
	return ts[0].wait()
}

fn wait_both(a thread int, b thread) int {
	b.wait()
	return a.wait()
}

fn test_spawn_thread_type() {
	ts := []thread int{}
	ts << spawn add(2, 3)
	assert first_of(ts) == 5

	a :thread int: spawn add(10, 1)
	b :thread: spawn noop()
	assert wait_both(a, b) == 11
}
