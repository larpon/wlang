$import mem

struct Conf {
	x int
}

alias ConfAlias = Conf

fn get(c &ConfAlias) int {
	return c.x
}

fn set(c &ConfAlias, v int) {
	c.x = v
}

fn test_alias_ref_to_struct() {
	nothing :&ConfAlias: nil
	assert nothing == nil

	c := &Conf{x: 3}
	p :&ConfAlias: c
	assert p != nil
	assert get(p) == 3
	set(p, 11)
	assert c.x == 11
	assert p.x == 11
	mem.free(c)
}
