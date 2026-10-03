fn fail(ok bool) !int {
	if ok {
		return 10
	}
	return error('nope', code: 4)
}

fn mid_prop(c &int, ok bool) !int {
	defer {
		*c = *c + 1
	}
	n := fail(ok)!
	return n + 1
}

fn ret_prop(c &int, ok bool) !int {
	defer {
		*c = *c + 1
	}
	return fail(ok)!
}

fn or_ret(c &int, ok bool) int {
	defer {
		*c = *c + 1
	}
	x := fail(ok) or { return -1 }
	return x
}

fn test_defer_on_error_paths() {
	count := 0

	a := mid_prop(&count, true) or {
		assert false
		0
	}
	assert a == 11
	assert count == 1

	b := mid_prop(&count, false) or {
		assert err.msg() == 'nope'
		assert err.code == 4
		-1
	}
	assert b == -1
	assert count == 2

	c := ret_prop(&count, true) or {
		assert false
		0
	}
	assert c == 10
	assert count == 3

	d := ret_prop(&count, false) or {
		assert err.code == 4
		-1
	}
	assert d == -1
	assert count == 4

	assert or_ret(&count, true) == 10
	assert count == 5

	assert or_ret(&count, false) == -1
	assert count == 6
}
