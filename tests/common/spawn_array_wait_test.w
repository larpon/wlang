fn square(n int) int {
	return n * n
}

fn test_spawn_array_wait() {
	ts := []thread int{}
	for i in 0..5 {
		ts << spawn square(i)
	}
	rs :: ts.wait()
	assert rs.len == 5
	for i in 0..5 {
		assert rs[i] == i * i
	}
}
