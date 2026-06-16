fn inner(ok bool) !int {
	if ok {
		return 10
	}
	return error('nope', code: 2)
}

fn via_bang(ok bool) !int {
	x := inner(ok)!
	return x + 1
}

fn via_return(ok bool) !int {
	return inner(ok)!
}

fn main() {
	a := via_bang(true) or {
		assert false
		0
	}
	assert a == 11

	b := via_bang(false) or {
		assert err.msg() == 'nope'
		assert err.code == 2
		-1
	}
	assert b == -1

	c := via_return(true) or {
		assert false
		0
	}
	assert c == 10

	d := via_return(false) or {
		assert err.code == 2
		-2
	}
	assert d == -2
}
