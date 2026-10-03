$import './test_modules/nestedifmod' as nested

fn main() {
	println(nested.name())
	it :: nested.Item{v: 4}
	println(it.show())
	println(it.v)
}
