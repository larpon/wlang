struct Counter {
	n int
}

struct CounterList {
	counters []Counter
}

fn (c &Counter) bump() int {
	c.n = c.n + 1
	return c.n
}

fn test_method_index_receiver_same_stmt() {
	arr := [Counter{}, Counter{}]
	assert '${arr[0].bump()} ${arr[0].bump()}'@temp == '1 2'
	assert arr[0].n == 2
	i := 1
	assert '${arr[i].bump()} ${arr[i].bump()} ${arr[i].bump()}'@temp == '1 2 3'
	assert arr[i].n == 3
	assert '${arr[0].bump()} ${arr[1].bump()}'@temp == '3 4'
	h := CounterList{
		counters: [Counter{}]
	}
	assert '${h.counters[0].bump()} ${h.counters[0].bump()}'@temp == '1 2'
	assert h.counters[0].n == 2
	println('${arr[0].n} ${arr[1].n} ${h.counters[0].n}')
	h.counters.free()
	arr.free()
}
