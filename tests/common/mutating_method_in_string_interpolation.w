struct Counter {
	state u32 = 7
}

fn (c &Counter) bump() u32 {
	c.state = c.state + 1
	return c.state
}

struct CounterBox {
	c Counter
}

fn main() {
	a := Counter{}
	assert '${a.bump()} ${a.bump()} ${a.state}' == '8 9 9'
	assert a.state == u32(9)

	b := Counter{}
	b.bump()
	b.bump()
	assert b.state == u32(9)

	h := CounterBox{}
	assert '${h.c.bump()}' == '8'
	assert h.c.state == u32(8)
}
