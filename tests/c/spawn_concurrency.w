$import async
$import mem

// NOTE: C backend only
c_workers :: 4

fn worker(started async.WaitGroup, m async.Mutex, total &void, id int) int {
	started.done()
	// Nobody gets past here, until all `c_workers` threads are done
	started.wait()

	m.lock()
	p := &int(total)
	*p = $to.<int>(total) + id
	m.unlock()
	return id * 2
}

fn main() {
	started := async.make_waitgroup()
	m := async.make_mutex()
	total := mem.calloc(usize(1), usize(4))

	started.add(i64(c_workers))

	ts := []thread int{}
	for id in 0..c_workers {
		ts << spawn worker(started, m, total, id)
	}

	doubled := ts.wait()
	assert doubled.len == c_workers
	for id in 0..c_workers {
		assert doubled[id] == id * 2
	}
	// 0 + 1 + 2 + 3
	assert $to.<int>(total) == 6

	mem.free(total)
	m.destroy()
	started.destroy()
}
