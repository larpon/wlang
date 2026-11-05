struct Box {
	m #[string]int
}

fn mp() #[string]int {
	m :: #{'k': 1}
	return m
}

fn nested() #[string][]int {
	a :: [1, 2]
	m :: #{'k': a}
	return m
}

fn opt(yes bool) ?#[string]int {
	if !yes {
		return none
	}
	m :: #{'k': 7}
	return m
}

fn res(yes bool) !#[string]int {
	if !yes {
		return error('nope')
	}
	m :: #{'k': 9}
	return m
}

fn (b Box) get() #[string]int {
	return b.m
}

fn test_map_as_fn_return_type() {
	assert mp().len == 1
	assert mp()['k'] == 1
	assert nested()['k'].len == 2

	if o := opt(true) {
		assert o['k'] == 7
	} else {
		assert false
	}
	if _ := opt(false) {
		assert false
	}

	r :: res(true) or {
		assert false
		return
	}
	assert r['k'] == 9
	failed := false
	_ := res(false) or {
		failed = err.msg() == 'nope'
		mp()
	}
	assert failed

	b := Box{m: mp()}
	assert b.get()['k'] == 1
	println('${mp().len} ${nested()['k'].len} ${b.get()['k']}')
}
