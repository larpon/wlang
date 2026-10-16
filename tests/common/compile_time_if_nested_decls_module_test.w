$import './test_modules/nestedifmod' as nested

fn test_compile_time_if_nested_decls_module() {
	println(nested.name())
	it :: nested.Item{v: 4}
	println(it.show())
	println(it.v)
}
