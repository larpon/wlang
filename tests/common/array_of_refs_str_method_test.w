struct Pt {
	x int
}

union Un {
	i int
	f f64
}

enum Ek {
	aa
	bb
}

fn test_array_of_refs_str_method() {
	nils := []&int{len: 2}
	assert nils.str() == '[nil, nil]'
	fixed_nils := [2]&int{}
	assert fixed_nils.str() == '[nil, nil]'

	a := 1
	b := 2
	refs := []&int{}
	refs << &a
	refs << &b
	assert refs.str() != '[nil, nil]'
	assert refs.str().len > 6

	e := Ek.bb
	enum_refs := [2]&Ek{&e, &e}
	assert enum_refs.str().len > 6

	p := &Pt{x: 5}
	q := &Pt{x: 6}
	println('${[2]&Pt{p, q}}'@temp)

	u := &Un{i: 3}
	println('${[2]&Un{u, u}}'@temp)

	nil_pts := []&Pt{len: 1}
	assert nil_pts.str() == '[nil]'
}
