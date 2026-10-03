struct Pt {
	x int
	y int
}

fn (p &Pt) sum() int {
	return p.x + p.y
}

alias PtRef = &Pt

struct PtRefContainer {
	p PtRef
}

fn bump(r PtRef) {
	r.x += 1
}

fn test_pointer_alias_member_access() {
	p := Pt{x: 3, y: 4}
	r := PtRef(&p)
	assert r.x == 3
	r.y = 10
	assert p.y == 10
	bump(r)
	assert p.x == 4
	assert r.sum() == 14

	refs := []PtRef{len: 2, init: r}
	assert refs[1].x == 4
	h := PtRefContainer{p: r}
	h.p.x = 7
	assert p.x == 7

	refs.free()
}
