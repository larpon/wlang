$import async

fn noop() {}

fn spawn_noop() bool {
	t :thread: spawn noop()
	t.wait()
	return async.nr_cpus() > 0
}
