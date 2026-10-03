struct Inner {
	v int
}

fn (i Inner) tag() int {
	return i.v + 1
}

alias MyAlias = Inner

fn test_alias_method_on_struct() {
	a := MyAlias{v: 41}
	// an `alias` has access to the same methods as the type it aliases
	assert a.tag() == 42
	println(a.tag())
}
