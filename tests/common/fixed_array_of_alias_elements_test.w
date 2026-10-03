struct Pt {
	x int
}

alias Id = u32
alias PtAl = Pt

struct FixedArrayContainer {
	ids [2]Id
	pts [2]PtAl
}

fn sum(ids [2]Id) u32 {
	return ids[0] + ids[1]
}

fn test_fixed_array_of_alias_elements() {
	a := Id(1)
	ids := [2]Id{a, Id(2)}
	assert sum(ids) == 3
	assert sum([2]u32{5, 6}) == 11

	total := u32(0)
	for _, v in [3]Id{a, a, a} {
		total += v
	}
	assert total == 3

	p := Pt{x: 3}
	pts := [2]PtAl{p, PtAl{x: 4}}
	assert pts[1].x == 4

	h := FixedArrayContainer{ids: [2]Id{a, a}, pts: pts}
	assert h.ids[1] == 1
	assert h.pts[0].x == 3
}
