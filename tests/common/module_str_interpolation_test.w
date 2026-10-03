$import './test_modules/strinterpmod' as strinterpmod

fn test_module_str_interpolation() {
	s := strinterpmod.describe(strinterpmod.Mode.two)
	assert s == 'mode: .two'
	println(s)
}
