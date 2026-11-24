fn half_of_even(x int) !int {
	if x % 2 == 0 {
		return x / 2
	}
	return error('odd ${x}')
}

fn quarter_of(x int, log &[]string) !int {
	defer {
		log << 'defer'
	}
	half := half_of_even(x) or { return error('wrapped ${err.msg()}') }
	return half_of_even(half)!
}

fn plus_one(x int, log &[]string) !int {
	defer {
		log << 'defer ${$returned}'
	}
	half :: half_of_even(x) or { return error('wrapped ${err.msg()}') }
	return half + 1
}

fn names_or_none(ok bool, log &[]string) ?[]string {
	defer {
		log << 'defer len ${$returned.len}'
	}
	if !ok {
		return none
	}
	return ['a', 'b']
}

fn test_defer_return_none_reads_zero_returned() {
	log := []string{}
	assert (names_or_none(true, &log) or { []string{} }).len == 2
	assert (names_or_none(false, &log) or { []string{} }).len == 0
	assert log == ['defer len 2', 'defer len 0']
}

fn test_defer_return_error_and_value_in_one_fn() {
	log := []string{}
	assert (quarter_of(8, &log) or { -1 }) == 2
	assert (quarter_of(3, &log) or {
		assert err.msg() == 'wrapped odd 3'
		-1
	}) == -1
	assert log == ['defer', 'defer']
	assert (plus_one(4, &log) or { -1 }) == 3
	assert log[2] == 'defer 3'
	assert (plus_one(5, &log) or { -1 }) == -1
	assert log.len == 4
}
