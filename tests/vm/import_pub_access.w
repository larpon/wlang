$import './test_modules/accessmod' as accessmod

fn main() {
	assert accessmod.answer() == 42
	b := accessmod.make_box(7)
	assert b.v == 7
	println('vis ok')
}
