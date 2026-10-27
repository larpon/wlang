fn double_into(out &int, n int) {
	*out = n * 2
}

fn spawn_doubles(count int) int {
	results := []int{len: count}
	ts := []thread{}
	for i in 0..count {
		ts << spawn double_into(&results[i], i)
	}
	ts.wait()
	ts.free()
	sum := 0
	for _, r in results {
		sum += r
	}
	results.free()
	return sum
}
