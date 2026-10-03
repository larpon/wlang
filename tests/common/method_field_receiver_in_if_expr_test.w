struct Counter {
	n int
}

struct App {
	a Counter
	b Counter
	c Counter
}

fn (c &Counter) bump() int {
	c.n = c.n + 1
	return c.n
}

fn test_method_field_receiver_in_if_expr() {
	app := App{}

	branch_only := if true { app.a.bump() } else { 0 }
	assert branch_only == 1
	assert app.a.n == 1

	cond_and_branch := if app.a.bump() == 2 { app.a.bump() } else { 0 }
	assert cond_and_branch == 3
	assert app.a.n == 3

	not_taken := if false { app.b.bump() } else { 9 }
	assert not_taken == 9
	assert app.b.n == 0

	k := 1
	matched := match k {
		1 { app.b.bump() }
		else { 0 }
	}
	assert matched == 1
	assert app.b.n == 1

	two_in_branch := if true { app.c.bump() + app.c.bump() } else { 0 }
	assert two_in_branch == 3
	assert app.c.n == 2
}
