$import async

// NOTE: C backend only
c_workers :: 3

fn my_id(started async.WaitGroup) u64 {
	started.done()
	started.wait()
	return async.thread_id()
}

fn main() {
	started := async.make_waitgroup()
	started.add(i64(c_workers))

	ts := []thread u64{}
	for _ in 0..c_workers {
		ts << spawn my_id(started)
	}
	ids :: ts.wait()

	main_id :: async.thread_id()
	assert ids.len == c_workers
	for i in 0..c_workers {
		assert ids[i] != u64(0)
		assert ids[i] != main_id
		for j in 0..c_workers {
			if i != j {
				assert ids[i] != ids[j]
			}
		}
	}

	started.destroy()
}
