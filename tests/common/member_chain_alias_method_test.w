struct Inner {
	v int
}

alias MyAlias = Inner

fn (a MyAlias) bump(by int) int {
	return a.v + by
}

fn test_member_chain_alias_method() {
	a := MyAlias{v: 5}
	assert a.bump(7) == 12
}
