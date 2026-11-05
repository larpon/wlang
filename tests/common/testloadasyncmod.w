$import async

fn square(n int) int {
	return n * n
}

fn wait_squares() int {
	ts := []thread int{}
	for i in 0..3 {
		ts << spawn square(i)
	}
	rs :: ts.wait()
	return rs[2]
}
