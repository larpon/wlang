$import './test_modules/ctreach' as ctreach

fn comptime_total() int {
	return ctreach.total(10)
}

fn comptime_same() bool {
	return ctreach.same(4, 4) && !ctreach.same(4, 5)
}

total :: $run comptime_total()
same :: $run comptime_same()

fn test_comptime_run_module_reach() {
	assert total == 15
	assert same
	assert ctreach.total(1) == 6
}
