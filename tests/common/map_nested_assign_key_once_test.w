counter := 0

fn next() int {
	counter = counter + 1
	return counter
}

struct Gg {
	deep #[int]#[int]#[int]int
}

fn test_map_nested_assign_key_once() {
	m1 := #[int]int{}
	m1[next()] = 5
	assert counter == 1
	assert m1[1] == 5

	counter = 0
	m := #[int]#[int]int{}
	m[next()][7] = 42
	assert counter == 1
	assert m[1][7] == 42

	counter = 0
	d := #[int]#[int]#[int]#[int]int{}
	d[next()][next()][next()][next()] = 8
	assert counter == 4
	assert d[1][2][3][4] == 8

	counter = 0
	g := Gg{}
	g.deep[next()][2][3] = 11
	assert counter == 1
	assert g.deep[1][2][3] == 11

	counter = 0
	r :: m[next()][7]
	assert counter == 1
	assert r == 42

	p := #[string]#[string]int{}
	k :: 'a'
	p[k]['b'] = 3
	p['c']['d'] = 4
	assert p['a']['b'] == 3
	assert p['c']['d'] == 4
}
