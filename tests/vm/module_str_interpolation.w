$import './test_modules/strinterpmod' as strinterpmod

fn main() {
	s := strinterpmod.describe(strinterpmod.Mode.two)
	assert s == 'mode: .two'
	println(s)
}
