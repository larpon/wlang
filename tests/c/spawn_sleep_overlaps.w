$import time

// NOTE: C backend only
c_workers :: 4
c_nap :: i64(60)

fn nap() i64 {
	time.sleep(time.millisecond * c_nap)
	return c_nap
}

fn main() {
	sw := time.new_stopwatch()

	ts := []thread i64{}
	for _ in 0..c_workers {
		ts << spawn nap()
	}
	napped :: ts.wait()
	elapsed :: sw.elapsed().milliseconds()

	assert napped.len == c_workers
	for n in napped {
		assert n == c_nap
	}
	assert elapsed >= c_nap
	assert elapsed < c_nap * i64(c_workers)
}
