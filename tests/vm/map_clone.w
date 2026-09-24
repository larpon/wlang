fn main() {
	a := #{'x': 1, 'y': 2}
	a.delete('y')
	b := a.clone()
	b['z'] = 3
	a['x'] = 10
	assert a.len == 1
	assert b.len == 2
	assert a['x'] == 10
	assert b['x'] == 1
	assert 'y' !in b
	assert b['z'] == 3
	println('${a.len} ${b.len} ${a['x']} ${b['x']} ${b['z']}')
	c := #[int]string{}
	for i in 0..100 {
		c[i] = 'v${i}'
	}
	d := c.clone()
	c.clear()
	assert d.len == 100
	assert d[42] == 'v42'
	println(d.len)
}
