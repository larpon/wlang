$import './test_modules/import_stages_mod' as ism

fn test_import_all_cat_stages() {
	assert (ism.cleanup_ok(true) or { -1 }) == 7
	assert (ism.cleanup_ok(false) or { -2 }) == -2

	assert ism.message(false) == 'code path'
	assert ism.message(true) == 'ok'

	p :: ism.platform()
	assert p.len > 0

	println('import stages ok')
}
