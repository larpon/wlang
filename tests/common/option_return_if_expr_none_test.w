struct Message {
	prio bool
}

fn flat(a bool) ?int {
	return if a { 1 } else { none }
}

fn nested(a bool, b bool) ?int {
	return if a {
		1
	} else {
		if b {
			2
		} else {
			none
		}
	}
}

fn else_if(a bool, b bool) ?int {
	return if a {
		1
	} else if b {
		2
	} else {
		none
	}
}

fn with_stmts(a bool, mut_count &int) ?Message {
	return if a {
		Message{
			prio: true
		}
	} else {
		*mut_count = *mut_count + 1
		none
	}
}

fn early_return(a bool, b bool) ?int {
	return if a {
		if b {
			return 7
		}
		1
	} else {
		none
	}
}

fn by_match(n int) ?int {
	return match n {
		0 { 10 }
		1 { 11 }
		else { none }
	}
}

fn unwrap(a bool) ?int {
	return if v := flat(a) { v * 2 } else { none }
}

fn res(a bool) !int {
	return if a { 3 } else { error('not a') }
}

fn pop_last(a []Message) ?Message {
	return if a.len > 10 {
		a[a.len - 1]
	} else {
		if a.len > 0 {
			a[a.len - 1]
		} else {
			none
		}
	}
}

fn test_flat() {
	assert (flat(true) or { -1 }) == 1
	assert (flat(false) or { -1 }) == -1
}

fn test_nested() {
	assert (nested(true, false) or { -1 }) == 1
	assert (nested(false, true) or { -1 }) == 2
	assert (nested(false, false) or { -1 }) == -1
}

fn test_else_if() {
	assert (else_if(false, true) or { -1 }) == 2
	assert (else_if(false, false) or { -1 }) == -1
}

fn test_with_stmts() {
	count := 0
	m :: with_stmts(true, &count) or { Message{} }
	assert m.prio
	if _ := with_stmts(false, &count) {
		assert false
	}
	assert count == 1
}

fn test_early_return() {
	assert (early_return(true, true) or { -1 }) == 7
	assert (early_return(true, false) or { -1 }) == 1
	assert (early_return(false, false) or { -1 }) == -1
}

fn test_by_match() {
	assert (by_match(1) or { -1 }) == 11
	assert (by_match(2) or { -1 }) == -1
}

fn test_unwrap() {
	assert (unwrap(true) or { -1 }) == 2
	assert (unwrap(false) or { -1 }) == -1
}

fn test_result() {
	assert (res(true) or { -1 }) == 3
	assert (res(false) or { -1 }) == -1
}

fn test_struct_value() {
	a := []Message{len: 1}
	m :: pop_last(a) or {
		assert false
		return
	}
	assert !m.prio
	empty := []Message{}
	if _ := pop_last(empty) {
		assert false
	}
}

fn comptime_nested() int {
	return nested(false, false) or { -1 }
}

ct_nested :: $run comptime_nested()

fn test_comptime() {
	assert ct_nested == -1
}
