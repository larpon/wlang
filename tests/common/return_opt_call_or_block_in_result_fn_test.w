fn opt(x int) ?int {
	if x >= 3 {
		return none
	}
	return x + 1
}

fn res(x int) !int {
	return opt(x) or { return error('too deep @${x}') }
}

fn res_value(x int) !int {
	return opt(x) or { 7 }
}

fn test_return_opt_call_or_block_in_result_fn() {
	r :: res(5) or {
		assert err.msg() == 'too deep @5'
		-1
	}
	assert r == -1
	assert res(1) or { -1 } == 2
	assert res_value(5) or { -1 } == 7
	assert res_value(1) or { -1 } == 2
	println('ok')
}
