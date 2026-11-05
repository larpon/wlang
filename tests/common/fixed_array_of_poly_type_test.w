struct Box.<$T> {
	v $T
}

struct Defaulted.<$T> {
	v $T = 3
}

struct Pair.<$K, $V> {
	k $K
	v $V
}

fn test_fixed_array_of_poly_type() {
	a :: [1]Box.<int>{init: Box.<int>{v: 3}}
	assert a[0].v == 3
	b :: [2]Box.<string>{Box.<string>{v: 'a'}, Box.<string>{v: 'b'}}
	assert b[1].v == 'b'
	c :: [1]Box.<Box.<int>>{init: Box.<Box.<int>>{v: Box.<int>{v: 7}}}
	assert c[0].v.v == 7

	d :: [3]Box.<int>{}
	assert d.len == 3
	assert d[0].v == 0

	e := [2]Box.<int>{}
	e[0] = Box.<int>{
		v: 5
	}
	assert e[0].v == 5
	assert e[1].v == 0

	f :: [3]Box.<int>{Box.<int>{v: 1}}
	assert f[0].v == 1
	assert f[2].v == 0

	g :: [2]Box.<Box.<int>>{}
	assert g[1].v.v == 0

	h :: [2]Pair.<string, int>{}
	assert h[0].v == 0

	i :: [2]Box.<string>{}
	assert i[0].v.len == 0

	j :: [2]Defaulted.<int>{}
	assert j[0].v == 3
	assert j[1].v == 3
}
