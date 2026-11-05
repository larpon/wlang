fn scoped(c &int) int {
	defer {
		*c = *c + 1
	}
	return 5
}

fn fn_mode(c &int) int {
	defer(fn) {
		*c = *c + $returned
	}
	return 7
}

fn in_loop(c &int) int {
	for i := 0; i < 3; i++ {
		defer {
			*c = *c + 1
		}
	}
	return *c
}

fn on_error(c &int, ok bool) !int {
	defer {
		*c = *c + 1
	}
	if !ok {
		return error('nope', code: 4)
	}
	return 10
}

fn use_scoped() int {
	count := 0
	a :: scoped(&count)
	return a + count
}

fn use_fn_mode() int {
	count := 0
	a :: fn_mode(&count)
	return a + count
}

fn use_in_loop() int {
	count := 0
	return in_loop(&count)
}

fn use_on_error() int {
	count := 0
	a :: on_error(&count, true) or { -1 }
	b :: on_error(&count, false) or { -1 }
	return a + b + count
}

ct_scoped :: $run use_scoped()
ct_fn_mode :: $run use_fn_mode()
ct_in_loop :: $run use_in_loop()
ct_on_error :: $run use_on_error()

fn test_comptime_run_fn_with_defer() {
	assert ct_scoped == 6
	assert ct_fn_mode == 14
	assert ct_in_loop == 3
	assert ct_on_error == 11

	inline_run :: $run use_scoped()
	assert inline_run == 6

	assert use_scoped() == 6
	assert use_fn_mode() == 14
	assert use_in_loop() == 3
	assert use_on_error() == 11
}
