$import './test_modules/polycmpmod' as polycmpmod

struct Pt {
	name string
}

fn local_pt(p &Pt) int {
	return int(p.name.len)
}

fn module_pt(p &polycmpmod.Pt) int {
	return p.x + p.y
}

fn pass_fn(f $F) $F {
	return f
}

fn test_poly_fn_types_of_same_named_structs() {
	// instantiate templates with two function types that have the same name - then take `Pt` of each module
	local := pass_fn(local_pt)
	other := pass_fn(module_pt)
	p := Pt{
		name: 'abcd'
	}
	q := polycmpmod.Pt{
		x: 1
		y: 2
	}
	assert local(&p) == 4
	assert other(&q) == 3
}
