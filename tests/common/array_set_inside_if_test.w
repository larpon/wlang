fn upd(a &[]int, idx int, v int) {
	if true {
		a[idx] = v
	}
}

fn test_array_set_inside_if() {
	a := [1, 2, 3]
	if true {
		a[0] = 99
	}
	assert a[0] == 99

	b := [10, 20, 30]
	i :: 2
	if i == 0 {
		b[0] = 100
	} else if i == 1 {
		b[1] = 200
	} else if i == 2 {
		if i > 0 {
			b[2] = 300
		}
	} else {
		b[0] = 999
	}
	assert b[2] == 300

	c := [0, 0, 0, 0, 0]
	for j := 0; j < c.len; j++ {
		if j % 2 == 0 {
			c[j] = 7
		}
	}
	assert c[0] == 7
	assert c[1] == 0
	assert c[2] == 7
	assert c[3] == 0
	assert c[4] == 7

	d := [0, 0, 0]
	upd(&d, 1, 42)
	assert d[1] == 42
}
