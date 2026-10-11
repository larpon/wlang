order := []string{}

fn mark(s string) int {
	order << s
	return 0
}

fn failing() !int {
	defer {
		mark('defer')
	}
	return error('e${mark('error')}'@error)
}

fn failing_with_code() !int {
	defer {
		mark('defer')
	}
	return error('code', code: 5)
}

fn failing_with_changed_text() !int {
	n := 1
	defer {
		n = 2
	}
	return error('n=${n}'@error)
}

fn test_return_error_runs_defer_after_the_message() {
	order.clear()
	got := failing() or {
		assert err.message == 'e0'
		-1
	}
	assert got == -1
	assert order.len == 2
	assert order[0] == 'error'
	assert order[1] == 'defer'
}

fn test_return_error_keeps_code() {
	got := failing_with_code() or {
		assert err.code == 5
		assert err.message == 'code'
		-1
	}
	assert got == -1
}

fn test_return_error_message_before_defer() {
	got := failing_with_changed_text() or {
		assert err.message == 'n=1'
		-1
	}
	assert got == -1
}
