struct Job {
	name string
	t    thread int
}

struct VoidJob {
	name string
	t    thread
}

fn work(n int) int {
	return n + 1
}

fn noop() {}

fn test_spawn_thread_in_struct() {
	j := Job{name: 'add', t: spawn work(1)}
	assert j.name == 'add'
	assert j.t.wait() == 2

	assert j.name.len == 3

	v := VoidJob{name: 'noop', t: spawn noop()}
	v.t.wait()
	assert v.name == 'noop'
}
