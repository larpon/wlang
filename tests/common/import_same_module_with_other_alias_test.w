$import './test_modules/aliasenummod' as aliasenummod
$import './test_modules/aliasusea' as aliasusea
$import './test_modules/aliasuseb' as aliasuseb
$import './test_modules/aliasusec' as aliasusec

fn test_one_module_file_is_one_module_whatever_alias_imports_it() {
	assert aliasusea.pick() == aliasenummod.Hint.b
	assert aliasuseb.first() == aliasenummod.Hint.a
	assert aliasusec.second() == aliasusea.pick()
}

fn test_alias_resolves_past_a_fn_named_like_the_module() {
	assert aliasuseb.pt_sum() == 13
}

fn test_alias_resolves_poly_types() {
	assert aliasuseb.boxed() == 11
}
