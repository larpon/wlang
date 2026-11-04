$import './test_modules/strinterpmod' as strinterpmod

fn test_module_str_interpolation() {
	s := strinterpmod.describe(.two)
	assert s == 'mode: .two'
	println(s)
}
