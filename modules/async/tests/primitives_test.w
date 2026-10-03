$import async

// Test `async` module synchronisation primitives (with no `spawn` used)
fn test_primitives() {
	assert async.nr_cpus() >= 1
	assert async.thread_id() != u64(0)
	assert async.thread_id() == async.thread_id()

	async.yield()

	m := async.make_mutex()
	m.lock()
	assert !m.try_lock()
	m.unlock()
	assert m.try_lock()
	m.unlock()
	m.destroy()

	rw := async.make_rwmutex()
	rw.wlock()
	rw.wunlock()
	rw.rlock()
	rw.runlock()
	assert rw.try_wlock()
	rw.wunlock()
	rw.destroy()

	wg := async.make_waitgroup()
	assert wg.count() == i64(0)
	wg.add(i64(3))
	assert wg.count() == i64(3)
	wg.done()
	assert wg.count() == i64(2)
	wg.add(i64(-2))
	assert wg.count() == i64(0)
	wg.wait() // should return immediately at zero
	wg.done() // should never go negative
	assert wg.count() == i64(0)
	wg.destroy()

	once := async.make_once()
	assert !once.done()
	assert once.enter()
	assert !once.enter()
	assert once.done()
	once.destroy()

	h := async.Handle{h: usize(0)}
	assert h.is_nil()
}
