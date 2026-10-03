struct Gg {
	arm_names #[int]string
	nested    #[string]#[string]int
}

fn (g &Gg) get(id int) string {
	arm := g.arm_names[id]
	if arm == '' {
		return 'empty'
	}
	return arm
}

fn (g &Gg) get_or(id int) string {
	arm := g.arm_names[id] or { 'fallback' }
	return arm
}

fn (g &Gg) deep(a string, b string) int {
	v := g.nested[a][b]
	return v
}

fn (g &Gg) direct(id int) string {
	return g.arm_names[id]
}

fn (g &Gg) has(id int) bool {
	return id in g.arm_names
}

fn (g &Gg) count() int {
	n := 0
	for _, _ in g.arm_names {
		n = n + 1
	}
	return n
}

fn test_member_map_read_in_decl() {
	g := Gg{}
	g.arm_names[3] = 'x'

	assert g.get(3) == 'x'
	assert g.get(9) == 'empty'
	assert g.get_or(3) == 'x'
	assert g.get_or(9) == 'fallback'
	assert g.direct(3) == 'x'
	assert g.has(3)
	assert !g.has(9)
	assert g.count() == 1

	g.nested['a']['b'] = 42
	assert g.deep('a', 'b') == 42
	assert g.deep('a', 'zz') == 0

	m := #[int]string{}
	m[1] = 'one'
	one := m[1]
	assert one == 'one'
}
