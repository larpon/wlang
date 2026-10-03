struct Inner {
	v int
}

struct Node {
	v     int
	inner Inner
	fixed [3]int
}

union Un {
	i int
	f f64
}

fn bump(p &int) {
	*p = *p + 1
}

fn test_amp_take_address_of_mixed() {
	n := Node{v: 1, inner: Inner{v: 10}, fixed: [3]int{}}
	bump(&n.v)
	bump(&n.inner.v)
	bump(&n.fixed[2])
	assert n.v == 2
	assert n.inner.v == 11
	assert n.fixed[2] == 1

	arr := [Node{v: 5}, Node{v: 6}]
	bump(&arr[1].v)
	assert arr[1].v == 7

	p := &Node{v: 100}
	bump(&p.v)
	assert p.v == 101

	q := &n.v
	*q = 42
	assert n.v == 42

	u := Un{i: 7}
	bump(&u.i)
	assert u.i == 8

	ip := &n.inner
	ip.v = 99
	assert n.inner.v == 99

	da := [1, 2, 3]
	bump(&da[0])
	assert da[0] == 2
}
