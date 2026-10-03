$import './test_modules/accessmod' as accessmod

fn test_import_pub_access() {
	assert accessmod.answer() == 42
	b := accessmod.make_box(7)
	assert b.v == 7
	println('vis ok')
}
