fn square(n int) int {
	return n * n
}

fn unrelated_parallel() int {
	ts := []thread int{}
	for i in 0..3 {
		ts << spawn square(i)
	}
	rs := ts.wait()
	return rs.len
}

fn nine() int {
	return square(3)
}

n :: $run nine()

fn test_comptime_run_reach_skips_unreachable() {
	assert n == 9
	assert unrelated_parallel() == 3
}
