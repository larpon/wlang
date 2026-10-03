$load './loaded_error_fns.w'

fn wrap(ok bool) !int {
	n := loaded_fail(ok)!
	return n + 1
}

fn test_err_from_loaded_file() {
	a := loaded_fail(false) or {
		assert err.msg() == 'loaded boom'
		assert err.code == 3
		err.code
	}
	assert a == 3

	b := wrap(true) or {
		assert false
		0
	}
	assert b == 8

	c := wrap(false) or {
		assert err.code == 3
		-1
	}
	assert c == -1
}
