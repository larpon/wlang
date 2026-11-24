fn inner() !int {
	return error('inner failed')
}

fn outer(log &[]string) !int {
	defer {
		log << 'deferred'
	}
	v :: inner() or {
		return error('outer: ${err.msg()}')
	}
	return v
}

fn test_defer_return_error_with_err_msg() {
	log := []string{}
	msg := ''
	outer(&log) or { msg = err.msg() }
	assert msg == 'outer: inner failed'
	assert log.len == 1
}
