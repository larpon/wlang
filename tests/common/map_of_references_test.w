struct Point {
	x int
	y int
}

fn test_map_of_references() {
	x := 42
	y := 7
	m := #{1: &x, 2: &y}
	p := m[1]
	assert *p == 42
	q :: m[2]
	assert *q == 7

	*p = 99
	assert x == 99

	z := 5
	m[3] = &z
	r :: m[3]
	assert *r == 5

	em := #[int]&int{}
	w := 11
	em[1] = &w
	assert *em[1] == 11

	pt := Point{x: 1, y: 2}
	sm :: #{1: &pt}
	sp :: sm[1]
	assert sp.x == 1
	assert sp.y == 2
}
