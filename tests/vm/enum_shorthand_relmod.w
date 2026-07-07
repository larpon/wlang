$import './test_modules/testrelmod' as relmod

fn main() {
	m :: relmod.Mode.two
	assert m == .two
	assert relmod.Mode.one == .one
	assert relmod.mode_value(.three) == 2
}
