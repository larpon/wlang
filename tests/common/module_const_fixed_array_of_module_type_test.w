$import './test_modules/fixedmodenummod' as fixedmodenummod

fn test_module_const_fixed_array_of_other_module_type() {
	assert fixedmodenummod.second() == 1
}
