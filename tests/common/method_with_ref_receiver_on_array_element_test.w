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

struct PtList {
	pts []Pt
}

fn test_method_with_ref_receiver_on_array_element() {
	ps := []Pt{}
	ps << Pt{x: 1, y: 1}
	ps << Pt{x: 2, y: 2}

	ps[0].x = 42
	assert ps[0].x == 42

	ps[1].bump()
	assert ps[1].x == 102
	assert ps[1].y == 2

	for i := 0; i < ps.len; i++ {
		ps[i].bump()
	}
	assert ps[0].x == 142
	assert ps[1].x == 202

	assert ps[0].add(5) == 147
	assert ps[0].x == 147

	assert ps[1].sum() == 204 // `p` receiver in `sum` is by-value, so it should not mutate the array instance
	assert ps[1].x == 202

	h := PtList{}
	h.pts << Pt{x: 7, y: 7}
	h.pts[0].bump()
	assert h.pts[0].x == 107

	nested := [][]Pt{}
	nested << []Pt{}
	nested[0] << Pt{x: 3, y: 3}
	nested[0][0].bump()
	assert nested[0][0].x == 103

	println('ok')
}
