$load './loaded_nested_if_decls.w'

fn test_compile_time_if_nested_decls_load() {
	println(loaded_who())
	l :: Loaded{v: 5}
	println(l.show())
	println(l.v)
}
