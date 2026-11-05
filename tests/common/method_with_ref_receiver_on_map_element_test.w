struct Pt {
	x int
	y int
}

fn (p &Pt) bump() {
	p.x = p.x + 100
}

fn (p &Pt) add(n int) int {
	p.x = p.x + n
	return p.x
}

fn (p Pt) sum() int {
	return p.x + p.y
}

struct PtMap {
	m #[string]Pt
}

fn test_method_with_ref_receiver_on_map_element() {
	m :: #{'k': Pt{x: 4, y: 1}, 'j': Pt{x: 5, y: 2}}

	m['k'].bump()
	assert m['k'].x == 104
	assert m['k'].y == 1
	assert m['j'].x == 5

	r :: m['k'].add(3)
	assert r == 107
	assert m['k'].x == 107

	s :: m['j'].sum() // `p` receiver in `sum` is by-value, so it should not mutate the map instance
	assert s == 7
	assert m['j'].x == 5

	for k in ['k', 'j'] {
		m[k].bump()
	}
	assert m['k'].x == 207
	assert m['j'].x == 105

	im :: #{1: Pt{x: 9, y: 9}}
	im[1].bump()
	assert im[1].x == 109

	h := PtMap{}
	h.m['z'] = Pt{x: 1, y: 1}
	h.m['z'].bump()
	assert h.m['z'].x == 101

	println('ok')
}
