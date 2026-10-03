fn test_array_push_inside_if() {
	a := [1, 2]
	if true {
		a << 99
	}
	assert a.len == 3
	assert a[2] == 99

	b := []int{}
	if true {
		b << 7
		b << 8
	}
	assert b.len == 2
	assert b[0] == 7
	assert b[1] == 8

	c := [10, 20]
	if false {
		c << 30
	}
	assert c.len == 2

	d := []int{}
	if false {
		d << 1
	} else {
		d << 2
	}
	assert d.len == 1
	assert d[0] == 2

	e := []int{}
	if true {
		if true {
			e << 5
		}
	}
	assert e.len == 1
	assert e[0] == 5
}
