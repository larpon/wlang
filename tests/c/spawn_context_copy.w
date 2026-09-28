$import async

fn index_later(started async.WaitGroup, release async.WaitGroup) int {
	started.done()
	release.wait()
	return context.user_index
}

fn main() {
	started := async.make_waitgroup()
	started.add(i64(1))
	release := async.make_waitgroup()
	release.add(i64(1))

	context.user_index = 7
	t := spawn index_later(started, release)
	context.user_index = 8
	started.wait()
	release.done()
	assert t.wait() == 7
	assert context.user_index == 8
}
