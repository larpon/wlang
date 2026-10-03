struct Counter {
	n int
}

struct Mid {
	c Counter
}

struct App {
	a Counter
	b Counter
	m Mid
}

fn (c &Counter) bump() int {
	c.n = c.n + 1
	return c.n
}

fn (c &Counter) get() int {
	return c.n
}

fn test_method_field_receiver_shared_temp() {
	app := App{}

	one :: app.a.bump()
	two :: app.a.bump()
	assert one == 1
	assert two == 2

	assert '${app.a.bump()} ${app.a.bump()} ${app.a.bump()}'@temp == '3 4 5'
	assert app.a.n == 5

	assert '${app.b.bump()} ${app.m.c.bump()}'@temp == '1 1'
	assert app.b.n == 1
	assert app.m.c.n == 1

	assert '${app.m.c.bump()} ${app.m.c.bump()}'@temp == '2 3'
	assert app.m.c.n == 3

	assert '${app.b.bump()} ${app.b.get()}'@temp == '2 2'
	assert app.b.n == 2
}
