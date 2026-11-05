fn fails() ! {
	return error('failure ${1 + 1}'@error)
}

fn test_string_at_error_marker() {
	fails() or {
		m :: err.msg()
		// `@error` message (`m`) is allocated via `context.error_allocator` so we test here using the
		// temp arena does not interfere with message `m`
		context.temp_allocator.reset()
		t :: 'clobber ${12345}'@temp
		assert t == 'clobber 12345'
		assert m == 'failure 2'
	}
	context.error_allocator.reset()
	fails() or {
		assert err.msg() == 'failure 2'
	}
	println('ok')
}
