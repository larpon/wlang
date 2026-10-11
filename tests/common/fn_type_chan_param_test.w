fn push_one(c chan int) int {
	c <- 1 or { return -1 }
	return c.len
}

fn apply(f fn (chan int) int, c chan int) int {
	return f(c)
}

fn test_fn_type_chan_param() {
	c := chan int{cap: 2}
	assert apply(push_one, c) == 1
	assert apply(fn(c chan int) int {
		c <- 2 or { return -1 }
		return c.len
	}, c) == 2
	f :fn (chan int) int: push_one
	assert f(chan int{cap: 1}) == 1
}
