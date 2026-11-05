struct Counter {
	n int
}

$if @os.linux || !@os.linux {
	counter :: Counter{n: 1}
	assert counter.n == 1
	println(counter.n)
	total := 0
	for i in 0..3 {
		total += i
	}
	assert total == 3
	defer {
		assert total == 3
	}
}
