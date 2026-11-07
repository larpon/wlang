$import './test_modules/runinfnmod' as runinfnmod

fn test_comptime_run_in_module_fn() {
	assert runinfnmod.compiled_total() == 6
	assert runinfnmod.compiled_triple() == 12
}
