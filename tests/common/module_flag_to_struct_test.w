$import './test_modules/flagmod' as flagmod

fn test_module_flag_to_struct() {
	assert flagmod.runner(['x', '--test-runner=dump']) == 'dump'
	assert flagmod.runner(['x']) == 'normal'
}
