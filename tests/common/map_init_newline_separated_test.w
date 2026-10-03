fn test_map_init_newline_separated() {
	m := #{
		'a': 1
		'b': 2
		'c': 3
	}
	assert m['a'] == 1
	assert m['b'] == 2
	assert m['c'] == 3
	assert m.len == 3
	inline := #{'x': 10, 'y': 20}
	assert inline['y'] == 20
	println('ok')
}
