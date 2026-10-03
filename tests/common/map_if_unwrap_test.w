struct Gg {
	names #[int]string
	nums  #[string]int
}

fn (g &Gg) opt(id int) string {
	if v := g.names[id] {
		return v
	}
	return 'none'
}

fn test_map_if_unwrap() {
	m := #[int]string{}
	m[1] = 'a'

	if v := m[1] {
		assert v == 'a'
	} else {
		assert false
	}

	hit := 0
	if v := m[2] {
		assert v == ''
		hit = 1
	}
	assert hit == 0

	if v := m[1] {
		assert v == 'a'
	}

	g := Gg{}
	g.names[3] = 'x'
	assert g.opt(3) == 'x'
	assert g.opt(9) == 'none'

	g.nums['k'] = 7
	if n := g.nums['k'] {
		assert n == 7
	} else {
		assert false
	}
	if n := g.nums['nope'] {
		assert n == 0
		assert false
	}
}
