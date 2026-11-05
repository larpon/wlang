$import './test_modules/testdefermod' as dm

fn direct() int {
	count := 0
	a :: dm.bump_in_defer(&count, true) or { -1 }
	return a + count
}

fn propagated() int {
	count := 0
	a :: dm.propagate(&count, true) or { -1 }
	return a + count
}

fn errored() int {
	count := 0
	a :: dm.propagate(&count, false) or { -1 }
	return a + count
}

ct_direct :: $run direct()
ct_propagated :: $run propagated()
ct_errored :: $run errored()

fn test_comptime_run_module_fn_with_defer() {
	assert ct_direct == 11
	assert ct_propagated == 22
	assert ct_errored == 10

	assert direct() == 11
	assert propagated() == 22
	assert errored() == 10
}
