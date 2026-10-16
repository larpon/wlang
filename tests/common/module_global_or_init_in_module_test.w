// NOTE: IMPORTANT: this program should not be converted to a `_test.w`.
// It tests a regression that does not show up if run from a `_test.w` ...
$import './test_modules/orinitmod' as orinitmod

fn test_module_global_or_init_in_module() {
	assert orinitmod.found == 'found'
	assert orinitmod.missing == 'default'
	assert orinitmod.missing_opt == 5
	assert orinitmod.missing_local == 6
	println('${orinitmod.found} ${orinitmod.missing} ${orinitmod.missing_opt} ${orinitmod.missing_local}')
}
