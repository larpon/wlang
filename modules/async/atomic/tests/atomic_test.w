$import async.atomic

struct Counter {
	value i64
}

fn count_up(c &Counter) {
	for _ in 0..1000 {
		atomic.fetch_add_i64(&c.value, 1)
	}
}

fn test_i64() {
	c := Counter{}
	atomic.store_i64(&c.value, -5)
	assert atomic.load_i64(&c.value) == -5
	assert atomic.fetch_add_i64(&c.value, 7) == -5
	assert atomic.load_i64(&c.value) == 2
	assert !atomic.compare_exchange_i64(&c.value, 3, 10)
	assert atomic.compare_exchange_i64(&c.value, 2, 10)
	assert atomic.load_i64(&c.value) == 10
}

fn test_i64_threads() {
	c := Counter{}
	threads := []thread{}
	for _ in 0..4 {
		threads << spawn count_up(&c)
	}
	for t in threads {
		t.wait()
	}
	threads.free()
	assert atomic.load_i64(&c.value) == 4000
}
