$import './test_modules/modifyownmod' as modifyownmod

fn test_module_calls_own_modify_template() {
	assert modifyownmod.made_x() == 3
}

fn test_module_run_of_own_fn() {
	assert modifyownmod.ran() == 4
}
