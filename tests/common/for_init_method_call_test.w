struct Counter {
	pos int
}

fn (c &Counter) peek(n int) int {
	return c.pos + n
}

fn test_for_init_method_call() {
	c := &Counter{}
	for t := c.peek(0); t < 3; t = c.peek(0) {
		c.pos++
	}
	assert c.pos == 3
}
