$import './test_modules/modifyifmod' as modifyifmod

fn test_module_template_modify_if_compiled() {
	assert modifyifmod.pick(5) == 5
}
