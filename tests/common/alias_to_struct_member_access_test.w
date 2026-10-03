struct Conf {
	x int
}

alias ConfAlias = Conf

fn f(c ConfAlias) int {
	return c.x
}

fn test_alias_to_struct_member_access() {
	assert f(Conf{x: 2}) == 2
	assert f(ConfAlias{x: 7}) == 7
	assert f(x: 9) == 9
}
