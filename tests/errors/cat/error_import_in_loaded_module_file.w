$import './test_modules/loadimportmod' as loadimportmod

fn main() {
	println('${loadimportmod.probe()}')
}
