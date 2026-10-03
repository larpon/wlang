$import './test_modules/initidentmod' as initidentmod

fn test_module_global_init_reads_code_global() {
	assert initidentmod.bits_ == 64
	assert initidentmod.bytes_ == 8
	println('ok')
}
