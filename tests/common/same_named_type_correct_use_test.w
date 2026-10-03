$import './test_modules/polycmpmod' as polycmpmod

struct Pt {
	x int
	y int
}

fn take(p Pt) int {
	return p.x
}

fn give() polycmpmod.Pt {
	return polycmpmod.Pt{x: 9, y: 9}
}

fn test_same_named_type_correct_use() {
	assert take(Pt{x: 1, y: 2}) == 1
	p :polycmpmod.Pt: polycmpmod.Pt{x: 5, y: 6}
	assert polycmpmod.same_pt(p, polycmpmod.Pt{x: 5, y: 6})
	assert give().x == 9
	local :Pt: Pt{x: 3, y: 4}
	assert local.y == 4
}
