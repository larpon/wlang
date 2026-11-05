$import './test_modules/testdefermod' as dm

fn test_defer_in_imported_module() {
	count := 0

	a :: dm.bump_in_defer(&count, true) or {
		assert false
		0
	}
	assert a == 10
	assert count == 1

	b :: dm.bump_in_defer(&count, false) or {
		assert err.msg() == 'nope'
		assert err.code == 4
		-1
	}
	assert b == -1
	assert count == 2

	c :: dm.propagate(&count, true) or {
		assert false
		0
	}
	assert c == 11
	assert count == 13

	d :: dm.propagate(&count, false) or {
		assert err.msg() == 'nope'
		assert err.code == 4
		-1
	}
	assert d == -1
	assert count == 24
}
