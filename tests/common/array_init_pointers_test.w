struct Node {
	v int
}

fn test_array_init_pointers() {
	p := &Node{v: 42}
	a := []&Node{len: 2, init: p}
	assert a.len == 2
	assert a[0].v == 42
	assert a[1].v == 42

	a[0].v = 99
	assert a[1].v == 99

	d := []&Node{len: 2}
	assert d[0] == nil
	assert d[1] == nil

	q := &Node{v: 7}
	d[0] = q
	assert d[0].v == 7
}
