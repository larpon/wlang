$import './test_modules/testerrmod' as errmod

fn wrap(ok bool) !int {
	n := errmod.fail_int(ok)!
	return n + 1
}

fn test_err_from_imported_module() {
	a := errmod.fail_int(true) or {
		assert false
		0
	}
	assert a == 42

	b := errmod.fail_int(false) or {
		assert err.msg() == 'boom from module'
		assert err.code == 0
		-1
	}
	assert b == -1

	s := errmod.fail_string(false) or {
		assert err.msg() == 'bad 42'
		assert err.code == 7
		'fallback'
	}
	assert s == 'fallback'

	c := wrap(true) or {
		assert false
		0
	}
	assert c == 43

	d := wrap(false) or {
		assert err.msg() == 'boom from module'
		-2
	}
	assert d == -2
}
