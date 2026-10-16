$load './loaded_spawn_void.w'

fn first_cell() int {
	if cells.len == 0 {
		return 0
	}
	c :: cells[0]
	return c
}

cells := []int{}

fn may_fail(fail bool) !int {
	if fail {
		return error('nope')
	}
	return 3
}

fn handled() string {
	v := may_fail(true) or { return err.msg() }
	return '${v}'
}

fn seven() int {
	return 7
}

baked :: $run seven()

fn uses_baked() int {
	return baked * 2
}

fn test_comptime_run_in_full_program() {
	assert baked == 7
	assert uses_baked() == 14
	assert first_cell() == 0
	assert handled() == 'nope'
	assert spawn_noop()
}
