$import './test_modules/samealiasusex' as samealiasusex
$import './test_modules/samealiasusey' as samealiasusey

fn test_same_alias_in_two_files_imports_two_modules() {
	assert samealiasusex.name() == 'x'
	assert samealiasusey.name() == 'y'
}
