fn count_defers(x int, runs &[]int) !int {
	defer {
		runs << x
	}
	err :: 5
	if x > 0 {
		return error('e ${err}')
	}
	return err
}

fn fail_with(x int) !int {
	if x < 0 {
		return error('negative')
	}
	return x
}

fn forward_err(x int, runs &[]int) !int {
	defer {
		runs << x
	}
	value :: fail_with(x) or { return error('wrapped ${err.msg()}') }
	return value
}

fn test_user_err_with_defer() {
	runs := []int{}
	assert count_defers(0, &runs) or { -1 } == 5
	failed :: count_defers(1, &runs) or {
		assert err.msg() == 'e 5'
		-2
	}
	assert failed == -2
	assert runs == [0, 1]
}

fn test_err_of_or_block_with_defer() {
	runs := []int{}
	assert forward_err(3, &runs) or { -1 } == 3
	failed :: forward_err(-2, &runs) or {
		assert err.msg() == 'wrapped negative'
		-2
	}
	assert failed == -2
	assert runs == [3, -2]
}
