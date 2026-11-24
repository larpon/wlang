struct ArrayRef {
	b &[]int
}

fn via_init(b &[]int) ArrayRef {
	return ArrayRef{
		b: b
	}
}

fn via_assign(b &[]int) ArrayRef {
	r := ArrayRef{
		b: nil
	}
	r.b = b
	return r
}

fn via_return(b &[]int) &[]int {
	return b
}

fn via_decl(b &[]int) &[]int {
	p :&[]int: b
	return p
}

fn test_array_value_into_reference() {
	xs := [1]
	r := via_init(&xs)
	r.b << 2
	assert xs.len == 2
	r = via_assign(&xs)
	r.b << 3
	assert xs.len == 3
	via_return(&xs) << 4
	assert xs.len == 4
	via_decl(&xs) << 5
	assert xs == [1, 2, 3, 4, 5]
}
