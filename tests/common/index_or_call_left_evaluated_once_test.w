struct CallCounter {
	calls int
}

fn (c &CallCounter) numbers() []int {
	c.calls += 1
	return [1, 2, 3]
}

fn (c &CallCounter) text() string {
	c.calls += 1
	return 'abc'
}

fn (c &CallCounter) lists() #[string][]int {
	c.calls += 1
	return #[string][]int{}
}

fn test_array_index_or_calls_left_once() {
	c := &CallCounter{}
	i :: 1
	assert (c.numbers()[i] or { 0 }) == 2
	assert c.calls == 1
	assert (c.numbers()[i + 5] or { -1 }) == -1
	assert c.calls == 2
	x :: c.numbers()[i] or {
		println('missing')
		0
	}
	assert x == 2
	assert c.calls == 3
}

fn test_string_index_or_calls_left_once() {
	c := &CallCounter{}
	assert (c.text()[2] or { `z` }) == `c`
	assert c.calls == 1
}

fn test_map_elem_push_calls_left_once() {
	c := &CallCounter{}
	c.lists()['a'] << 5
	assert c.calls == 1
}
