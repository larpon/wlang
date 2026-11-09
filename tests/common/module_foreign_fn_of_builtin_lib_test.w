$import './test_modules/foreignlibmod' as foreignlibmod

fn test_module_foreign_fn_of_builtin_lib() {
	assert foreignlibmod.abs_of(-7) == 7
	assert foreignlibmod.abs_of(3) == 3
}
