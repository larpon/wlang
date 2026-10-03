$import './test_modules/inopmod' as inopmod

fn test_in_operator_in_module() {
	assert inopmod.in_fixed_array_literal(2)
	assert !inopmod.in_fixed_array_literal(9)
	assert inopmod.in_const_fixed_array('c')
	assert !inopmod.in_const_fixed_array('z')
	assert inopmod.in_array_literal('y')
	assert !inopmod.in_array_literal('q')
	assert inopmod.in_dynamic_array('y')
	assert !inopmod.in_dynamic_array('q')
	assert inopmod.in_map('a')
	assert !inopmod.in_map('b')
	assert inopmod.not_in_fixed_array_literal(9)
	assert !inopmod.not_in_fixed_array_literal(2)
}
