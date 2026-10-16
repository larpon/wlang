$import './test_modules/point_mod' as point_mod

fn test_comptime_run_module_heap_alloc() {
	result :: $run point_mod.sum_of_new_point()
	println(result.str())
	assert result == 11
}
