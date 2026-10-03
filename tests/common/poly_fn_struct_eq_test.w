$import './test_modules/polycmpmod' as polycmpmod

struct Pt {
	x int
	y int
}

pub fn same(a $T, b $T) bool {
	return a == b
}

pub fn differs(a $T, b $T) bool {
	return a != b
}

pub fn same_via(a $T, b $T) bool {
	return same(a, b)
}

pub fn (p Pt) matches(other $T) bool {
	return p == other
}

fn test_poly_fn_struct_eq() {
	assert same(Pt{x: 1, y: 2}, Pt{x: 1, y: 2})
	assert !same(Pt{x: 1, y: 2}, Pt{x: 9, y: 2})
	assert same([1, 2, 3], [1, 2, 3])
	assert !same([1, 2], [3, 4])
	assert same(#{'a': 1}, #{'a': 1})
	assert same([2]int{init: 5}, [2]int{init: 5})

	assert same(1, 1)
	assert same('a', 'a')

	assert differs(Pt{x: 1, y: 2}, Pt{x: 9, y: 2})
	assert !differs(Pt{x: 1, y: 2}, Pt{x: 1, y: 2})

	assert same_via(Pt{x: 3, y: 4}, Pt{x: 3, y: 4})
	assert Pt{x: 1, y: 2}.matches(Pt{x: 1, y: 2})
	assert !Pt{x: 1, y: 2}.matches(Pt{x: 1, y: 9})

	assert polycmpmod.same(polycmpmod.Pt{x: 1, y: 2}, polycmpmod.Pt{x: 1, y: 2})
	assert !polycmpmod.same(polycmpmod.Pt{x: 1, y: 2}, polycmpmod.Pt{x: 3, y: 2})
	assert polycmpmod.same(7, 7)
	assert polycmpmod.same_pt(polycmpmod.Pt{x: 5, y: 6}, polycmpmod.Pt{x: 5, y: 6})

	println('ok')
}
