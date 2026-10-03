$import './test_modules/globalarraymod' as globalarraymod

fn test_module_global_array_literal() {
	assert globalarraymod.squares_len() == 4
	assert globalarraymod.at(3) == 16
	assert globalarraymod.names_len() == 2
	assert globalarraymod.name(1) == 'bc'
	assert globalarraymod.lanes_sum() == 33
	println('ok')
}
