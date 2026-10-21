$import './test_modules/error_c_only' as c_only

fn main() {
	println(c_only.name())
}
