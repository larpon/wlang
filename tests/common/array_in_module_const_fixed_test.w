$import './test_modules/strconstintermod' as strconstintermod

fn test_array_in_module_const_fixed() {
	assert '==' in strconstintermod.c_ops
	assert '<' in strconstintermod.c_ops
	assert '>' !in strconstintermod.c_ops
}
