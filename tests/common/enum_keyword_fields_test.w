enum Op {
	nil
	true
	false
	return
	return_value
	not
	in
	match
	loop = 10
	constant
}

fn (o Op) is_return() bool {
	return o == .return || o == .return_value
}

fn test_enum_keyword_fields() {
	o := Op.return
	assert o == Op.return
	assert int(o) == 3
	assert o.is_return()

	o2 := Op(4)
	assert o2 == .return_value
	assert o2.is_return()

	o3 :Op: .nil
	assert int(o3) == 0
	assert !o3.is_return()

	b := Op.true
	s := match b {
		.true { 'yes' }
		.false { 'no' }
		else { 'other' }
	}
	assert s == 'yes'

	assert int(Op.not) == 5
	assert int(Op.in) == 6
	assert int(Op.match) == 7
	assert int(Op.loop) == 10
	assert int(Op.constant) == 11
}
