struct Od {
	v int
}

fn (a &Od) == (b &Od) bool {
	return a.v % 2 == b.v % 2
}

struct OdPair {
	o Od
	n int
}

union Un {
	i int
	f f64
}

fn (a &Un) == (b &Un) bool {
	return a.i == b.i
}

fn test_user_operator_on_elements() {
	x := [Od{v: 2}]
	y := [Od{v: 4}]
	assert x == y
	assert [Od{v: 1}] != y

	assert OdPair{o: Od{v: 2}, n: 1} == OdPair{o: Od{v: 4}, n: 1}
	assert OdPair{o: Od{v: 1}, n: 1} != OdPair{o: Od{v: 4}, n: 1}

	m1 := #{'a': Od{v: 2}}
	m2 := #{'a': Od{v: 4}}
	assert m1 == m2

	u1 := Un{i: 1}
	u2 := Un{i: 1}
	assert u1 == u2
	assert u1 in [u2]
	us := []Un{}
	us << Un{i: 5}
	assert Un{i: 5} in us
	assert Un{i: 6} !in us

	println('ok')
}
