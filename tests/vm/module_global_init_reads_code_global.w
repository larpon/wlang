$import './test_modules/initidentmod' as initidentmod

fn main() {
	assert initidentmod.bits_ == 64
	assert initidentmod.bytes_ == 8
	println('ok')
}
