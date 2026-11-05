fn test_map_in_conditions() {
	m := #{1: 10, 2: 20}

	if m[1] == 10 {
		assert true
	} else {
		assert false
	}

	if 1 in m {
		assert true
	} else {
		assert false
	}
	if 5 !in m {
		assert true
	} else {
		assert false
	}

	label :: if m[9] == 1 {
		'a'
	} else if m[2] == 20 {
		'b'
	} else {
		'c'
	}
	assert label == 'b'

	if true {
		v :: m[1]
		assert v == 10
	}

	if m[1] == 10 && m[2] == 20 {
		assert true
	} else {
		assert false
	}
	if (1 in m) && m[1] > 5 {
		assert true
	} else {
		assert false
	}

	c := #{1: 0}
	for c[1] < 3 {
		c[1] = c[1] + 1
	}
	assert c[1] == 3

	steps := 0
	for c[1] > 0 {
		c[1] = c[1] - 1
		if c[1] == 1 {
			continue
		}
		steps = steps + 1
	}
	assert steps == 2

	g :: #{0: 5, 1: 6, 2: 0}
	count := 0
	for i := 0; g[i] > 0; i = i + 1 {
		count = count + 1
	}
	assert count == 2
}
