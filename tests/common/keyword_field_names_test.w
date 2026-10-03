struct Input {
	type  int
	match string
	in    bool
}

union Raw {
	type int
	f    f32
}

enum Kind {
	type
	match
	none
}

fn test_keyword_field_names() {
	i := Input{
		type:  7
		match: 'yes'
		in:    true
	}
	assert i.type == 7
	assert i.match == 'yes'
	assert i.in
	i.type = 8
	assert i.type == 8

	u := Raw{type: 42}
	assert u.type == 42

	k := Kind.match
	assert k == .match
	assert k != .type
	assert int(Kind.type) == 0
	assert Kind.none == Kind.none
	println('ok')
}
