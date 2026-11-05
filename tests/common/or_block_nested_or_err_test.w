fn fail(msg string) !int {
	return error(msg)
}

fn ok_int() !int {
	return 7
}

fn cleanup() ! {
	return error('cleanup failed')
}

fn outer_return_err() !int {
	v :: fail('outer error') or {
		cleanup() or {}
		return err
	}
	return v
}

fn test_or_block_nested_or_err() {
	r :: outer_return_err() or {
		assert err.msg() == 'outer error'
		-1
	}
	assert r == -1

	// `err` read between and after nested `or { }` block should be the *outer* error...
	x :: fail('outer error') or {
		fail('inner error') or {
			assert err.msg() == 'inner error'
			0
		}
		assert err.msg() == 'outer error'
		cleanup() or {}
		assert err.msg() == 'outer error'
		1
	}
	assert x == 1

	// succeeded nested call does not mess with outer `err` either...
	z :: fail('first') or {
		n :: ok_int() or { -5 }
		assert n == 7
		assert err.msg() == 'first'
		3
	}
	assert z == 3
	println('ok')
}
