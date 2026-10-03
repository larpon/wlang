$import './test_modules/runstrmod' as runstrmod

fn seven() int {
	return 7
}

n :: $run seven()

fn test_comptime_run_module_enum_str() {
	assert runstrmod.name(.green) == '.green'
	assert n == 7
}
