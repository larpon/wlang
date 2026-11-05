$import time
$import './test_modules/fieldconstmod' as fieldconstmod

fn local_named_like_module_globals() int {
	second :: 3
	return second
}

fn param_named_like_module_globals(second int) int {
	return second + 1
}

fn test_module_globals_with_same_name() {
	assert fieldconstmod.second == 1000
	assert fieldconstmod.scaled(2) == 2000
	assert i64(time.second) == 1000000000
	assert local_named_like_module_globals() == 3
	assert param_named_like_module_globals(10) == 11
}
