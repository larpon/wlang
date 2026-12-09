fn check(ok bool) !bool {
	if ok {
		return true
	}
	return error('nope')
}

fn value(ok bool) !int {
	if ok {
		return 1
	}
	return error('nope')
}

fn in_if_cond(c &int, ok bool) !int {
	defer {
		*c = *c + 1
	}
	if !check(ok)! {
		return 0
	}
	return 1
}

fn in_match_subject(c &int, ok bool) !int {
	defer {
		*c = *c + 1
	}
	match check(ok)! {
		true {
			return 1
		}
		else {
			return 0
		}
	}
}

fn in_return_if(c &int, ok bool) !int {
	defer {
		*c = *c + 1
	}
	return if check(ok)! { 1 } else { 0 }
}

fn in_binary(c &int, ok bool) !int {
	defer {
		*c = *c + 1
	}
	x :: 1 + value(ok)!
	return x
}

fn in_nested_or(c &int, ok bool) int {
	defer {
		*c = *c + 1
	}
	x :: 1 + (value(ok) or { return -1 })
	return x
}

fn test_defer_runs_on_propagate_inside_expressions() {
	count := 0
	assert in_if_cond(&count, true) or { -1 } == 1
	assert in_if_cond(&count, false) or { -1 } == -1
	assert in_match_subject(&count, true) or { -1 } == 1
	assert in_match_subject(&count, false) or { -1 } == -1
	assert in_return_if(&count, true) or { -1 } == 1
	assert in_return_if(&count, false) or { -1 } == -1
	assert in_binary(&count, true) or { -1 } == 2
	assert in_binary(&count, false) or { -1 } == -1
	assert in_nested_or(&count, true) == 2
	assert in_nested_or(&count, false) == -1
	assert count == 10
}
