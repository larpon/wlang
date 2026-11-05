fn wrap_plain() int {
	n :: later_num()
	return n + 1
}

fn wrap_result() !int {
	n :: later_fail(true)!
	return n + 1
}

fn later_num() int {
	return 7
}

fn later_fail(ok bool) !int {
	if ok {
		return 7
	}
	return error('nope')
}

fn test_fn_declared_after_use_with_err_return() {
	assert wrap_plain() == 8
	r :: wrap_result() or {
		assert false
		0
	}
	assert r == 8
}
