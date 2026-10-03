struct Bumper {
	v int
}

fn (b Bumper) bump(by int) int {
	return b.v + by
}

fn test_member_chain_method_as_fn_value() {
	b := Bumper{v: 5}
	func := b.bump
	assert func(Bumper{v: 10}, 7) == 17
}
