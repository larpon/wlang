pub struct Counter {
	n int
}

pub fn (a &Counter) == (b &Counter) bool {
	return a.n == b.n
}

pub fn (c &Counter) bump(by int) int {
	c.n = c.n + by
	return c.n
}

pub fn (c &Counter) never_called() int {
	return -1
}

pub fn new_counter(start int) Counter {
	return Counter{n: start}
}

pub fn total(start int) int {
	c := new_counter(start)
	c.bump(2)
	return c.bump(3)
}

pub fn same(a int, b int) bool {
	return new_counter(a) == new_counter(b)
}
