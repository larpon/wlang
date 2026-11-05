struct Cnt {
	x int
}

fn (c &Cnt) add(n int) int {
	c.x = c.x + n
	return c.x
}

fn test_map_read_is_same_in_same_stmt() {
	m := #[string]Cnt{}
	m['a'] = Cnt{x: 104}
	m['b'] = Cnt{x: 10}
	assert '${m['a'].add(3)} ${m['a'].x}' == '107 107'

	assert m['a'].x == 107

	assert '${m['a'].x} ${m['b'].x}' == '107 10'

	assert '${m['b'].add(1)} ${m['b'].add(2)}' == '11 13'

	k :: 'b'
	assert '${m[k].add(5)} ${m[k].x}' == '18 18'

	m['b'] = Cnt{x: 100}
	assert m['b'].x == 100

	assert '${m['zz'] or { Cnt{x: -1} }.x} ${m['a'].x}' == '-1 107'
}
