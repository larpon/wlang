fn test_array_init_primitives() {
	a := []int{cap: 100, len: 10, init: 42}
	assert a.len == 10
	assert a.cap == 100
	assert a[0] == 42
	assert a[9] == 42

	a << 7
	assert a.len == 11
	assert a[10] == 7

	d := []int{len: 5}
	assert d.len == 5
	assert d[0] == 0
	assert d[4] == 0

	c := []int{cap: 8}
	assert c.len == 0
	assert c.cap == 8

	bumped := []int{cap: 3, len: 10}
	assert bumped.len == 10
	assert bumped.cap == 10

	n := 4
	r := []int{cap: n * 5, len: n, init: n + 1}
	assert r.len == 4
	assert r.cap == 20
	assert r[3] == 5

	u := []u8{len: 3, init: 255}
	assert u[2] == 255
	ud := []u8{len: 2}
	assert ud[0] == 0

	f := []f64{len: 2, init: 3.5}
	assert f[0] == 3.5
	assert f[1] == 3.5
	fd := []f64{len: 1}
	assert fd[0] == 0.0

	b := []bool{len: 2, init: true}
	assert b[0] == true
	assert b[1] == true
	bd := []bool{len: 2}
	assert bd[0] == false

	s := []string{len: 2, init: 'hi'}
	assert s[0] == 'hi'
	assert s[1] == 'hi'
	sd := []string{len: 2}
	assert sd[0] == ''
}
